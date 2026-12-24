# aspects/antigravity.nix
# Aspect: Google Antigravity CLI (`agy`) & unified `ai` workflow CLI
_: {
  den.aspects.antigravity.homeManager =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      globalGemini = "${config.home.homeDirectory}/workspace/nixos/config/gemini/GEMINI.md";
      jq = lib.getExe pkgs.jq;

      preGuardScript = pkgs.writeShellScript "agy-pre-guard" ''
        exec ${lib.getExe pkgs.python3} ${../scripts/agy-pre-guard.py}
      '';

      postFormatScript = pkgs.writeShellScript "agy-post-format" ''
        payload=$(cat)
        {
          IFS= read -r err || true
          IFS= read -r cwd || true
          IFS= read -r path || true
        } < <(
          printf '%s' "$payload" | ${jq} -r '
            (if .error then "1" else "" end),
            (.cwd // .workspacePaths[0] // ""),
            (.toolCall.args.Path // .toolCall.args.path // "")
          ' 2>/dev/null || true
        )
        if [ -n "$err" ]; then
          printf '{}\n'
          exit 0
        fi
        if [ -n "$path" ] && [ "''${path#/}" = "$path" ] && [ -n "$cwd" ]; then
          path="$cwd/$path"
        fi
        if [ -n "$path" ] && [ -f "$path" ]; then
          case "$path" in
            *.nix)  ${lib.getExe pkgs.nixfmt} -- "$path" >/dev/null 2>&1 || true ;;
            *.py)   ${lib.getExe pkgs.ruff} format --no-cache -- "$path" >/dev/null 2>&1 || true ;;
            *.lua)  ${lib.getExe pkgs.stylua} -- "$path" >/dev/null 2>&1 || true ;;
            *.luau) ${lib.getExe pkgs.stylua} -- "$path" >/dev/null 2>&1 || true ;;
            *.sh)   ${lib.getExe pkgs.shfmt} -w -- "$path" >/dev/null 2>&1 || true ;;
          esac
        fi
        printf '{}\n'
      '';

      ollamaWarm = pkgs.writeShellApplication {
        name = "ollama-warm";
        runtimeInputs = [
          pkgs.coreutils
          pkgs.curl
          pkgs.util-linux
          pkgs.ollama-cuda
        ];
        text = builtins.readFile ../scripts/ollama-warm.sh;
      };

      ai = pkgs.writeShellApplication {
        name = "ai";
        runtimeInputs =
          (with pkgs; [
            bash
            repomix
            fd
            fzf
            python3
            wl-clipboard
            util-linux
            xdg-utils
            libnotify
            coreutils
            gnugrep
            gnused
            gawk
            curl
            jq
            less
            bat
          ])
          ++ [ ollamaWarm ];
        runtimeEnv = {
          AISYS_SCRIPT = "${../scripts/aisys.py}";
          SECRET_SCAN_SCRIPT = "${../scripts/secret-scan.sh}";
        };
        text = builtins.readFile ../scripts/ai.sh;
      };

      localWorkerMcp = pkgs.writeShellApplication {
        name = "local-worker-mcp";
        runtimeInputs = [
          pkgs.python3
          pkgs.ollama-cuda
          ollamaWarm
        ];
        text = ''
          exec python3 -B ${../scripts/local-worker-mcp.py} "$@"
        '';
      };
    in
    {
      home = {
        packages = [
          ai
          ollamaWarm
          pkgs.ollama-cuda
        ];
        sessionVariables.OLLAMA_MODELS = "${config.xdg.dataHome}/ollama/models";
        file = {
          ".gemini/GEMINI.md".source = config.lib.file.mkOutOfStoreSymlink globalGemini;
          ".gemini/config/hooks.json".text = builtins.toJSON {
            elio-guardrails = {
              PreToolUse = [
                {
                  matcher = "read_file|write_file|edit_file|run_command";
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
          local_worker = {
            command = lib.getExe localWorkerMcp;
          };
        };

        permissions = {
          allow = [
            "read_file(/nix)"
            "read_file(/run/current-system)"
            "read_file(/run/booted-system)"
            "read_file(/run/opengl-driver)"
            "read_file(/etc)"
            "write_file(/tmp)"
            "command(nix eval)"
            "command(nix flake show)"
            "command(nix flake metadata)"
            "command(nixfmt)"
            "command(statix)"
            "command(deadnix)"
            "command(shellcheck)"
            "command(shfmt)"
            "command(stylua)"
            "command(ruff)"
            "command(basedpyright)"
            "command(tokei)"
            "command(umbriel config validate)"
            "command(repo-check)"
            "command(git status)"
            "command(git diff)"
            "command(git log)"
            "command(git show)"
            "command(git branch)"
            "command(git rev-parse)"
            "command(fd)"
            "command(rg)"
          ];

          # Terminal sandbox requires absolute paths for global read_file/write_file deny rules
          # (relative paths like `.env` or `data/` cause `sandbox configuration error: non-absolute file path`).
          deny = [
            "read_file(${config.home.homeDirectory}/.ssh)"
            "write_file(${config.home.homeDirectory}/.ssh)"
            "read_file(${config.home.homeDirectory}/.config/rclone)"
            "write_file(${config.home.homeDirectory}/.config/rclone)"
            "read_file(${config.home.homeDirectory}/.config/gh)"
            "write_file(${config.home.homeDirectory}/.config/gh)"
            "read_file(${config.home.homeDirectory}/.config/ai)"
            "write_file(${config.home.homeDirectory}/.config/ai)"
            "read_file(${config.home.homeDirectory}/.config/syncthing)"
            "write_file(${config.home.homeDirectory}/.config/syncthing)"
            "read_file(${config.home.homeDirectory}/.config/npm)"
            "write_file(${config.home.homeDirectory}/.config/npm)"
            "read_file(${config.home.homeDirectory}/.config/docker)"
            "write_file(${config.home.homeDirectory}/.config/docker)"
            "read_file(${config.home.homeDirectory}/.local/share/gnupg)"
            "write_file(${config.home.homeDirectory}/.local/share/gnupg)"
            "read_file(${config.home.homeDirectory}/.local/share/keyrings)"
            "write_file(${config.home.homeDirectory}/.local/share/keyrings)"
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
            "command(git add)"
            "command(git commit)"
            "command(git checkout)"
            "command(git switch)"
            "command(git restore)"
            "command(git reset)"
            "command(git merge)"
            "command(git rebase)"
            "command(git cherry-pick)"
            "command(git revert)"
            "command(git stash)"
            "command(git tag)"
            "command(git pull)"
            "command(git fetch)"
            "command(git mv)"
            "command(git rm)"
            "command(git config)"
            "command(git remote)"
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
          agentMode = "accept-edits";
          enableTerminalSandbox = true;
          toolPermission = "proceed-in-sandbox";
          allowNonWorkspaceAccess = false;
          altScreenMode = "never";
          artifactReviewPolicy = "always-proceed";
          showTips = false;
          showFeedbackSurvey = false;
          notifications = true;
          pickerGrouping = "grouped";
          editor = "nvim";
          useTerminalCursor = true;
          colorScheme = "terminal";
          usageIndicators = [
            "context"
            "quota"
            "reset"
          ];
          editorMode = "vim";
          vimInsertFirst = true;
          verbosity = "medium";
          useG1Credits = false;
          runningLightSpeed = "off";
          copyOnSelect = false;
        };
      };
    };
}
