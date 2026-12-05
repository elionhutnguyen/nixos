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

      preGuardPy = pkgs.writeText "agy-pre-guard.py" ''
        import fnmatch
        import json
        import os
        import re
        import shlex
        import sys

        SENSITIVE_PATTERNS = (
            ".env",
            ".env.*",
            "*.key",
            "*.pem",
            "id_ed25519*",
            "rclone.conf",
            "hosts.yml",
        )
        SEPARATORS = {";", "&&", "||", "|", "&", "\n"}
        VAR_ASSIGN_RE = re.compile(r"^[A-Za-z_][A-Za-z0-9_]*=")
        VALUE_FLAGS = {
            "git": {"-C", "-c", "--git-dir", "--work-tree", "--namespace", "--config-env"},
            "uv": {"--directory", "--project", "--config-file", "--cache-dir", "--python"},
            "gh": {"-R", "--repo", "--hostname"},
        }


        def emit(decision, reason=None):
            payload = {"decision": decision}
            if reason:
                payload["reason"] = reason
            sys.stdout.write(json.dumps(payload) + "\n")


        def strip_wrappers(seg):
            idx = 0
            n = len(seg)
            while idx < n:
                tok = seg[idx]
                if VAR_ASSIGN_RE.match(tok):
                    idx += 1
                    continue
                base = os.path.basename(tok)
                if base == "command":
                    idx += 1
                    while idx < n and seg[idx] in {"-p", "-v", "-V", "--"}:
                        end = seg[idx] == "--"
                        idx += 1
                        if end:
                            break
                    continue
                if base == "builtin":
                    idx += 1
                    continue
                if base == "env":
                    idx += 1
                    while idx < n:
                        t = seg[idx]
                        if VAR_ASSIGN_RE.match(t) or t in {
                            "-i",
                            "-0",
                            "--ignore-environment",
                            "--null",
                        }:
                            idx += 1
                        elif t in {"-u", "--unset", "-C", "--chdir", "-S", "--split-string"}:
                            idx += 2
                        elif t.startswith(("--unset=", "--chdir=", "--split-string=")):
                            idx += 1
                        elif t == "--":
                            idx += 1
                            break
                        else:
                            break
                    continue
                break
            return idx


        def positional_args(prog, rest):
            vflags = VALUE_FLAGS.get(prog, set())
            pos = []
            i = 0
            after_dd = False
            while i < len(rest):
                tok = rest[i]
                if not after_dd:
                    if tok == "--":
                        after_dd = True
                        i += 1
                        continue
                    if tok in vflags:
                        i += 2
                        continue
                    if tok.startswith("-") and tok != "-":
                        i += 1
                        continue
                pos.append(tok)
                i += 1
            return pos


        def check_command(cmdline):
            try:
                lexer = shlex.shlex(cmdline, posix=True, punctuation_chars=";&|\n")
                lexer.whitespace_split = True
                tokens = list(lexer)
            except ValueError:
                return "force_ask", "Could not safely parse shell command"

            segments = []
            cur = []
            for tok in tokens:
                if tok in SEPARATORS:
                    if cur:
                        segments.append(cur)
                        cur = []
                else:
                    cur.append(tok)
            if cur:
                segments.append(cur)

            ask_reason = None
            for seg in segments:
                idx = strip_wrappers(seg)
                if idx >= len(seg):
                    continue
                prog = os.path.basename(seg[idx])
                rest = seg[idx + 1 :]
                pos = positional_args(prog, rest)

                if prog == "uv" and (pos[:1] == ["pip"] or pos[:2] == ["tool", "install"]):
                    return "deny", f"Blocked global/imperative uv command: uv {' '.join(pos[:2])}"
                if prog == "gh" and pos[:2] == ["auth", "token"]:
                    return "deny", "Blocked gh auth token exposure"

                if prog == "git":
                    if pos[:1] == ["push"]:
                        ask_reason = ask_reason or "Confirm git push"
                    elif pos[:1] == ["clean"]:
                        ask_reason = ask_reason or "Confirm git clean"
                    elif pos[:1] == ["reset"] and "--hard" in rest:
                        ask_reason = ask_reason or "Confirm destructive git reset --hard"
                elif prog == "gh":
                    if pos[:2] == ["repo", "delete"]:
                        ask_reason = ask_reason or "Confirm gh repo delete"
                    elif pos[:2] == ["pr", "merge"]:
                        ask_reason = ask_reason or "Confirm gh pr merge"
                    elif pos[:1] == ["release"]:
                        ask_reason = ask_reason or "Confirm gh release"
                    elif pos[:1] == ["api"]:
                        ask_reason = ask_reason or "Confirm gh api"

            if ask_reason:
                return "force_ask", ask_reason
            return "allow", None


        def main():
            try:
                raw = sys.stdin.read()
                data = json.loads(raw) if raw.strip() else {}
            except Exception:
                emit("allow")
                return

            tool = data.get("toolCall") or {}
            name = tool.get("name") or ""
            args = tool.get("args") or {}

            if name in {"read_file", "write_file", "edit_file"}:
                path = str(args.get("Path") or args.get("path") or "")
                base = os.path.basename(path.rstrip("/"))
                if base and any(fnmatch.fnmatch(base, pat) for pat in SENSITIVE_PATTERNS):
                    emit("deny", f"Blocked {name} on sensitive file: {base}")
                    return
                emit("allow")
                return

            if name == "run_command":
                cmdline = str(args.get("CommandLine") or args.get("commandLine") or "")
                decision, reason = check_command(cmdline)
                emit(decision, reason)
                return

            emit("allow")


        if __name__ == "__main__":
            main()
      '';

      preGuardScript = pkgs.writeShellScript "agy-pre-guard" ''
        exec ${lib.getExe pkgs.python3} ${preGuardPy}
      '';

      postFormatScript = pkgs.writeShellScript "agy-post-format" ''
        payload=$(cat)
        err=$(printf '%s' "$payload" | ${jq} -r '.error // empty' 2>/dev/null || true)
        if [ -n "$err" ]; then
          printf '{}\n'
          exit 0
        fi
        cwd=$(printf '%s' "$payload" | ${jq} -r '.cwd // .workspacePaths[0] // empty' 2>/dev/null || true)
        path=$(printf '%s' "$payload" | ${jq} -r '.toolCall.args.Path // .toolCall.args.path // empty' 2>/dev/null || true)
        if [ -n "$path" ] && [ "''${path#/}" = "$path" ] && [ -n "$cwd" ]; then
          path="$cwd/$path"
        fi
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
