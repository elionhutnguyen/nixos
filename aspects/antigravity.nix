# aspects/antigravity.nix
# Aspect: Google Antigravity CLI (`agy`) tuned for Google AI Pro efficiency
_: {
  den.aspects.antigravity.homeManager =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      agyDir = "${config.home.homeDirectory}/workspace/ai-instructions";
      jq = lib.getExe pkgs.jq;

      statusLineScript = pkgs.writeShellScript "agy-statusline" ''
        exec ${jq} -r '
          (if .agent_state then
            (if .agent_state == "idle" or .agent_state == "READY" then "\u001b[32m● " + .agent_state + "\u001b[0m"
             elif .agent_state == "working" or .agent_state == "WORKING" or .agent_state == "THINKING" or .agent_state == "TOOL" then "\u001b[35m● " + .agent_state + "\u001b[0m"
             else "\u001b[33m● " + .agent_state + "\u001b[0m" end)
           else null end) as $st |
          (if .context_window.used_percentage != null then
            "\u001b[36mctx " + (.context_window.used_percentage | round | tostring) + "%\u001b[0m"
           else null end) as $ctx |
          (if .vcs.branch then
            "\u001b[34m" + .vcs.branch + (if .vcs.dirty then "*" else "" end) + "\u001b[0m"
           else null end) as $git |
          (if .sandbox.enabled == true then "\u001b[32msandbox\u001b[0m"
           elif .sandbox.enabled == false then "\u001b[31munsandboxed\u001b[0m"
           else null end) as $sb |
          [$st, $ctx, $git, $sb] | map(select(. != null)) | join(" │ ")
        '
      '';

      titleScript = pkgs.writeShellScript "agy-title" ''
        exec ${jq} -r '
          (.agent_state // "idle") as $st |
          ((.workspace.current_dir // .cwd // "~") | split("/") | map(select(length > 0)) | last // "/") as $dir |
          (if ($st | ascii_downcase) == "idle" or ($st | ascii_downcase) == "ready" then "🟢" else "🟣" end) as $icon |
          "\($icon) agy: \($dir) (\($st | ascii_downcase))"
        '
      '';

      preGuardScript = pkgs.writeShellScript "agy-pre-guard" ''
        path=$(${jq} -r '.toolCall.args.Path // .toolCall.args.path // empty')
        base="''${path##*/}"
        case "$base" in
          .env|.env.*|*.key|*.pem|id_ed25519*|rclone.conf|hosts.yml)
            exec ${jq} -cn --arg reason "Blocked edit to sensitive file: $base" '{"decision":"deny","reason":$reason}'
            ;;
          *)
            printf '{"decision":"allow"}\n'
            ;;
        esac
      '';

      postFormatScript = pkgs.writeShellScript "agy-post-format" ''
        path=$(${jq} -r '.toolCall.args.Path // .toolCall.args.path // empty')
        if [ -n "$path" ] && [ -f "$path" ]; then
          case "$path" in
            *.nix) ${lib.getExe pkgs.nixfmt} "$path" >/dev/null 2>&1 || true ;;
            *.py)  ${lib.getExe pkgs.ruff} format "$path" >/dev/null 2>&1 || true ;;
            *.lua) ${lib.getExe pkgs.stylua} "$path" >/dev/null 2>&1 || true ;;
            *.sh)  ${lib.getExe pkgs.shfmt} -w "$path" >/dev/null 2>&1 || true ;;
          esac
        fi
        printf '{}\n'
      '';
    in
    {
      home.file = {
        ".gemini/GEMINI.md".source = config.lib.file.mkOutOfStoreSymlink "${agyDir}/GEMINI.md";
        ".gemini/config/skills".source = config.lib.file.mkOutOfStoreSymlink "${agyDir}/skills";
        ".gemini/config/hooks.json".text = builtins.toJSON {
          elio-guardrails = {
            PreToolUse = [
              {
                matcher = "write_file|edit_file";
                hooks = [
                  {
                    type = "command";
                    command = "${preGuardScript}";
                    timeout = 10;
                  }
                ];
              }
            ];
            PostToolUse = [
              {
                matcher = "write_file|edit_file";
                hooks = [
                  {
                    type = "command";
                    command = "${postFormatScript}";
                    timeout = 20;
                  }
                ];
              }
            ];
          };
        };
      };

      programs.antigravity-cli = {
        enable = true;

        # Merge declarative settings into a writable file on activation so
        # Google AI Pro OAuth sign-in can persist auth state in settings.json.
        mutableSettings = true;

        mcpServers = {
          nixos = {
            command = lib.getExe' pkgs.uv "uvx";
            args = [ "mcp-nixos" ];
          };
          context7 = {
            serverUrl = "https://mcp.context7.com/mcp";
          };
        };

        permissions = {
          allow = [
            "read_file(/nix)"
            "read_file(/run)"
            "read_file(/etc)"
            "read_file(${config.home.homeDirectory}/workspace)"
            "write_file(/tmp)"
            "command(nix eval)"
            "command(nix flake show)"
            "command(nix flake metadata)"
            "command(git)"
            "command(gh)"
            "command(fd)"
            "command(rg)"
            "command(nixfmt)"
            "command(statix)"
            "command(deadnix)"
            "command(shellcheck)"
            "command(shfmt)"
            "command(stylua)"
            "command(trash-put)"
            "command(python3)"
            "command(pytest)"
            "command(ruff)"
            "command(basedpyright)"
            "command(uv)"
            "command(sqlite3)"
            "command(duckdb)"
            "command(repomix)"
            "command(aipack)"
            "command(tokei)"
            "command(xh)"
          ];

          # Terminal sandbox requires absolute paths for global read_file/write_file deny rules
          # (relative paths like `.env` or `data/` cause `sandbox configuration error: non-absolute file path`).
          deny = [
            "read_file(${config.home.homeDirectory}/.ssh)"
            "read_file(${config.home.homeDirectory}/.config/rclone)"
            "read_file(${config.home.homeDirectory}/.config/gh)"
            "read_file(/home/data)"
            "command(rm)"
            "command(sudo)"
            "command(gh auth token)"
            "command(nix-env)"
            "command(nix profile)"
            "command(nix-collect-garbage)"
            "command(uv tool install)"
            "command(uv pip)"
          ];

          ask = [
            "command(git push)"
            "command(git reset --hard)"
            "command(git clean)"
            "command(gh repo delete)"
            "command(gh pr merge)"
            "command(gh release)"
            "command(gh api)"
            "command(nh)"
            "command(nixos-rebuild)"
            "command(nix build)"
            "command(nix run)"
            "command(nix develop)"
            "command(nix shell)"
            "command(nix flake check)"
            "command(nix flake update)"
            "command(nix flake lock)"
            "command(rclone)"
          ];
        };

        settings = {
          agentMode = "auto";
          enableTerminalSandbox = true;
          toolPermission = "proceed-in-sandbox";
          allowNonWorkspaceAccess = false;
          altScreenMode = "always";
          artifactReviewPolicy = "always-proceed";
          showTips = false;
          showFeedbackSurvey = false;
          notifications = true;
          pickerGrouping = "grouped";
          editor = "nvim";
          useTerminalCursor = true;
          statusLine = {
            type = "command";
            command = "${statusLineScript}";
            stack_with_default = true;
          };
          title = {
            type = "command";
            command = "${titleScript}";
          };
        };
      };
    };
}
