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
            "nix": {"--arg", "--argstr", "--override-input", "-I", "--inputs-from", "--eval-store", "--store"},
        }
        TWO_VALUE_FLAGS = {
            "nix": {"--option"},
        }
        REQUIRED_NIX_FLAGS = {
            "--offline",
            "--no-write-lock-file",
            "--no-update-lock-file",
            "--no-allow-import-from-derivation",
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
            two_vflags = TWO_VALUE_FLAGS.get(prog, set())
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
                    if tok in two_vflags:
                        i += 3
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

                if prog in {"rm", "sudo", "nix-env", "nix-collect-garbage"}:
                    return "deny", f"Blocked dangerous/imperative command: {prog}"
                if prog == "nix" and pos[:1] == ["profile"]:
                    return "deny", "Blocked imperative nix profile command"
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
                elif prog == "uv":
                    if pos[:1] in (["sync"], ["add"], ["run"]):
                        ask_reason = ask_reason or f"Confirm uv {pos[0]}"
                elif prog == "nix":
                    if pos[:1] == ["eval"] or pos[:2] in (["flake", "show"], ["flake", "metadata"]):
                        missing = sorted(REQUIRED_NIX_FLAGS - set(rest))
                        if missing:
                            subcmd = " ".join(pos[:2]) if pos[:1] == ["flake"] else pos[0]
                            ask_reason = ask_reason or f"Confirm nix {subcmd} missing required flags: {' '.join(missing)}"

            if ask_reason:
                return "force_ask", ask_reason
            return "allow", None


        def main():
            try:
                raw = sys.stdin.read()
                data = json.loads(raw) if raw.strip() else {}
            except Exception:
                emit("force_ask", "Hook failed to parse JSON payload")
                return

            tool = data.get("toolCall") or {}
            name = tool.get("name") or ""
            args = tool.get("args") or {}

            if name in {"read_file", "write_file", "edit_file"}:
                path = str(args.get("Path") or args.get("path") or "")
                norm = os.path.normpath(path) if path else ""
                base = os.path.basename(norm) if norm else ""
                if norm.endswith(("/checkai/env", "/ai/env")) or norm in {"checkai/env", "ai/env"}:
                    emit("deny", f"Blocked {name} on sensitive file: {norm}")
                    return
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

      aisysScript = pkgs.writeText "aisys.py" ''
        import argparse
        import pathlib
        import sys


        def resolve_target(target, global_path):
            if target == "global":
                if not global_path.is_file():
                    print(f"ai instructions: global file not found: {global_path}", file=sys.stderr)
                    sys.exit(1)
                return global_path
            p = pathlib.Path(target).expanduser()
            if p.is_file():
                return p.resolve()
            if p.is_dir():
                candidate = p / "GEMINI.md"
                if candidate.is_file():
                    return candidate.resolve()
            if target not in (".", "..") and not p.is_absolute() and not target.startswith("~"):
                ws_candidate = pathlib.Path.home() / "workspace" / target / "GEMINI.md"
                if ws_candidate.is_file():
                    return ws_candidate.resolve()
            print(
                f"ai instructions: target not found: {target} (expected 'global', file, dir with GEMINI.md, or ~/workspace/{target}/GEMINI.md)",
                file=sys.stderr,
            )
            sys.exit(1)


        def main():
            parser = argparse.ArgumentParser(prog="ai instructions")
            parser.add_argument("--global", dest="global_file", required=True, help="Path to Global GEMINI.md")
            parser.add_argument(
                "targets",
                nargs="*",
                help="Targets to combine in order ('global', project name, dir, or file; defaults to 'global')",
            )
            args = parser.parse_args()

            global_path = pathlib.Path(args.global_file).expanduser().resolve()
            targets = args.targets or ["global"]

            resolved = []
            seen = set()
            for target in targets:
                p = resolve_target(target, global_path)
                if p not in seen:
                    seen.add(p)
                    resolved.append(p)

            sections = []
            labels = []
            for p in resolved:
                content = p.read_text(encoding="utf-8").strip()
                if content:
                    sections.append(content)
                if p == global_path:
                    label = "global"
                elif p.name == "GEMINI.md" and p.parent.name:
                    label = f"{p.parent.name}/{p.name}"
                else:
                    label = p.name
                labels.append(label)

            compiled = "\n\n---\n\n".join(sections) + ("\n" if sections else "")
            sys.stdout.write(compiled)

            size_bytes = len(compiled.encode("utf-8"))
            size_kb = size_bytes / 1024
            tokens = max(1, round(size_bytes / 4))
            summary = " + ".join(labels)
            print(
                f"ai instructions: {summary} — {size_kb:.1f} KB (~{tokens} tokens)",
                file=sys.stderr,
            )


        if __name__ == "__main__":
            main()
      '';

      ai = pkgs.writeShellApplication {
        name = "ai";
        runtimeInputs = with pkgs; [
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
        ];
        text = ''
          usage() {
            cat <<'EOF'
          Usage: ai <check|instructions|pack> [args...]

          Unified AI workflow CLI.

          Subcommands:
            check [add|clear|edit|fast|deep|opus|send|back] [args...]
                                     Multi-source compose/edit & cross-model verifier (default: deep)
            instructions [-p|--print] [global|project|dir|file]...
                                     Combine GEMINI.md / Markdown instructions and copy
            pack [-f|--file] [path...] [-- repomix-flags...]
                                     Pack files/folders via repomix into /tmp/ai-pack-*.md

          Options:
            -h, --help               Show this help message
          EOF
          }

          usage_check() {
            cat <<'EOF'
          Usage: ai check <subcommand> [options] [path...]

          Multi-source compose/edit & cross-model verifier (defaults to deep: agy Claude Opus medium).

          Subcommands:
            add [path...]            Stage clipboard (0 args), stdin ('-'), files, or packed dirs to stage.md
            clear                    Clear the staged sources buffer (stage.md)
            edit [target]            Edit staged/clipboard draft in $EDITOR, then pick or run target
            fast [-e] [-c] [path...] Copy audit prompt and open Claude Web
            deep [-e] [-c] [path...] Audit via agy Claude Opus medium (default; fallback: Claude Web)
            opus [-e] [-c] [path...] Alias for deep
            send [claude|gpt|ds|pplx] [-e] [-c] [path...]
                                     Copy audit prompt and open target web chat (default: claude)
            back [-e]                Wrap reviewer reply on clipboard in reconciliation prompt

          Options:
            -e, --edit               Open combined draft in ''${EDITOR:-nvim} before sending
            -c, --clip               Include current clipboard alongside staged/path sources
            -h, --help               Show this help message
          EOF
          }

          usage_instructions() {
            cat <<'EOF'
          Usage: ai instructions [-p|--print] [global|project|dir|file]...

          Combine selected GEMINI.md / Markdown files (default: global) in order into
          plain system-prompt Markdown and copy to the Wayland clipboard (or print with -p).

          Options:
            -p, --print   Print compiled Markdown to stdout without touching clipboard
            -h, --help    Show this help message
          EOF
          }

          usage_pack() {
            cat <<'EOF'
          Usage: ai pack [-f|--file] [path...] [-- repomix-flags...]

          Pack directories or files via repomix into /tmp/ai-pack-*.md and copy raw
          Markdown text to the Wayland clipboard by default.

          Options:
            -f, --file   Copy a file:// URI list (text/uri-list) instead of raw Markdown text
            -h, --help   Show this help message
            --           Forward remaining flags directly to repomix
          EOF
          }

          cmd_check() {
            umask 077

            local ACTION="deep"
            local TARGET=""
            if [[ $# -gt 0 ]]; then
              case "$1" in
                -h|--help)
                  usage_check
                  exit 0
                  ;;
                add|clear|edit|fast|deep|opus|send|back)
                  ACTION="$1"
                  shift
                  ;;
                -e|--edit|-c|--clip)
                  ACTION="deep"
                  ;;
                -*)
                  printf 'ai check: unknown option: %s\n' "$1" >&2
                  usage_check >&2
                  exit 1
                  ;;
                *)
                  printf 'ai check: unknown subcommand: %s\n' "$1" >&2
                  usage_check >&2
                  exit 1
                  ;;
              esac
            fi

            local CONFIG_BASE="''${XDG_CONFIG_HOME:-$HOME/.config}"
            local CONFIG_FILE="$CONFIG_BASE/ai/env"
            if [[ ! -f "$CONFIG_FILE" && -f "$CONFIG_BASE/checkai/env" ]]; then
              CONFIG_FILE="$CONFIG_BASE/checkai/env"
            fi

            AGY_OPUS_MODEL="claude-opus-5-5-medium"
            AGY_EFFORT="medium"
            if [[ -f "$CONFIG_FILE" ]]; then
              # shellcheck source=/dev/null
              source "$CONFIG_FILE"
            fi

            local LOG_DIR="''${XDG_RUNTIME_DIR:-/tmp}/ai-''${UID}"
            local WORK_DIR="$LOG_DIR/agy_sandbox"
            local STAGE_FILE="$LOG_DIR/stage.md"
            mkdir -p "$LOG_DIR" "$WORK_DIR"
            chmod 700 "$LOG_DIR" "$WORK_DIR"

            notify() {
              notify-send "ai check" "$1" || true
              printf '[ai check] %s\n' "$1" >&2
            }

            acquire_stage_lock() {
              exec 8>"$LOG_DIR/stage.lock"
              flock -w 5 8
            }

            release_stage_lock() {
              exec 8>&- || true
            }

            acquire_check_lock() {
              exec 9>"$LOG_DIR/check.lock"
              if ! flock -n 9; then
                notify "Already running — ignoring duplicate trigger."
                exit 0
              fi
            }

            clip_get() {
              wl-paste -n --type text 2>/dev/null || true
            }

            clip_set() {
              printf '%s' "$1" | wl-copy >/dev/null 2>&1
            }

            contains_secrets() {
              grep -Eiq '(sk-[a-zA-Z0-9_-]{16,}|nvapi-[a-zA-Z0-9_-]{16,}|AIza[0-9A-Za-z_-]{35}|gh[pousr]_[A-Za-z0-9]{20,}|AKIA[0-9A-Z]{16}|hf_[A-Za-z0-9]{20,}|eyJ[A-Za-z0-9_-]{10,}\.eyJ|-----BEGIN [A-Z ]*PRIVATE KEY-----)' <<< "$1"
            }

            is_optimal() {
              local cleaned
              cleaned=$(printf '%s' "$1" | tr -d '\r' | sed -e '/^[[:space:]]*$/d' -e 's/^[[:space:]`*#]*//' -e 's/[[:space:]`*.]*$//')
              [[ "$cleaned" == "STATUS: OPTIMAL" ]]
            }

            build_audit_prompt() {
              cat <<EOF
          Ignore any formatting rules that add a TLDR, preamble, or wrapper text when replying STATUS: OPTIMAL.

          You are a strict, independent peer reviewer. Audit the draft below ONLY for:
          1. Hallucinated facts, citations, numbers, APIs, or CLI flags
          2. Logic gaps, framing bias, hidden assumptions, or safety/privacy risks
          3. Simpler, higher-accuracy alternatives

          Report ONLY Critical errors and Major upgrades, ranked by impact.
          If the draft is accurate, safe, and already solid, reply ONLY with:
          STATUS: OPTIMAL

          --- DRAFT TO AUDIT ---
          $1
          EOF
            }

            build_reconcile_prompt() {
              local label="$1"
              local audit="$2"
              cat <<EOF
          An independent peer reviewer ($label) audited your previous draft.
          Evaluate every critique below by tagging each point:
          - [CONCEDE] — valid issue; accept and fix
          - [REBUT] — reviewer is mistaken; explain briefly why
          - [UNCERTAIN] — needs verification or user decision

          Then end with ONE clean, complete replacement block incorporating all [CONCEDE] fixes.

          --- REVIEWER AUDIT ($label) ---
          $audit
          EOF
            }

            handle_result() {
              local label="$1"
              local reply="$2"
              printf '%s\n' "$reply" > "$LOG_DIR/02_audit_reply.md"
              if is_optimal "$reply"; then
                notify "PASS (''${label}): STATUS: OPTIMAL — clipboard kept."
                return 0
              fi
              local reconciled
              reconciled=$(build_reconcile_prompt "$label" "$reply")
              clip_set "$reconciled"
              notify "Done (''${label}) -> Press Ctrl+V back in AI Studio!"
            }

            fallback_claude_web() {
              local prompt="$1"
              local reason="$2"
              clip_set "$prompt"
              nohup xdg-open "https://claude.ai/new" </dev/null >/dev/null 2>&1 &
              notify "''${reason} — audit prompt copied & opened Claude Web."
            }

            format_source_block() {
              local idx="$1"
              local label="$2"
              local content="$3"
              printf '## Source %d: %s\n\n%s\n' "$idx" "$label" "$content"
            }

            read_source_arg() {
              local src="$1"
              local tmp
              if [[ "$src" == "-" ]]; then
                cat
              elif [[ -f "$src" ]]; then
                cat -- "$src"
              elif [[ -d "$src" ]]; then
                tmp=$(mktemp "$LOG_DIR/repomix.XXXXXX.md")
                fd --hidden --exclude .git --type f --absolute-path . "$src" | sort -u | repomix --stdin --output "$tmp" >/dev/null
                cat -- "$tmp"
                rm -f -- "$tmp"
              else
                printf 'ai check: path not found: %s\n' "$src" >&2
                exit 1
              fi
            }

            edit_in_nvim() {
              local initial="$1"
              local hint="$2"
              local edit_file="$LOG_DIR/edit_draft.md"
              {
                printf '<!-- %s -->\n' "$hint"
                printf '<!-- :wq to continue | :cq or empty buffer to abort -->\n'
                printf '<!-- -->\n'
                printf '%s\n' "$initial"
              } > "$edit_file"

              if ! "''${EDITOR:-nvim}" "$edit_file"; then
                notify "Edit aborted (:cq) — staged sources preserved."
                exit 0
              fi

              local cleaned
              cleaned=$(sed -e '/^<!--.*-->$/d' "$edit_file")
              if [[ -z "''${cleaned//[[:space:]]/}" ]]; then
                notify "Empty buffer — aborted (staged sources preserved)."
                exit 0
              fi
              EDIT_RESULT="$cleaned"
            }

            clear_stage_file() {
              acquire_stage_lock
              : > "$STAGE_FILE"
              release_stage_lock
            }

            run_agy() {
              local model="$1"
              local label="$2"
              local prompt="$3"
              local reply
              if reply=$(cd "$WORK_DIR" && agy --sandbox --settings '{"allowNonWorkspaceAccess":false,"permissions":{"deny":["read_file(*)","write_file(*)","command(*)","read_url(*)","execute_url(*)","download_url(*)"]}}' --model "$model" --effort "$AGY_EFFORT" --disable-slash-commands --output-format text --print-timeout 90s -p="$prompt" 2>>"$LOG_DIR/last_error.log") && [[ -n "''${reply//[[:space:]]/}" ]]; then
                handle_result "$label" "$reply"
                return 0
              fi
              return 1
            }

            send_draft() {
              local mode="$1"
              local target="$2"
              local draft="$3"
              local used_stage="$4"

              if [[ -z "''${draft//[[:space:]]/}" ]]; then
                notify "Draft is empty — copy text, stage with 'ai check add', or pass a path."
                exit 1
              fi

              acquire_check_lock
              if contains_secrets "$draft"; then
                notify "ABORTED: Possible secret/API key/private key detected."
                exit 1
              fi
              printf '%s\n' "$draft" > "$LOG_DIR/01_draft.md"

              local prompt url
              prompt=$(build_audit_prompt "$draft")
              case "$mode" in
                fast)
                  clip_set "$prompt"
                  nohup xdg-open "https://claude.ai/new" </dev/null >/dev/null 2>&1 &
                  notify "Audit prompt copied & opened Claude Web."
                  ;;
                deep|opus)
                  notify "Auditing via agy ($AGY_OPUS_MODEL, $AGY_EFFORT)..."
                  if ! run_agy "$AGY_OPUS_MODEL" "agy $AGY_OPUS_MODEL ($AGY_EFFORT)" "$prompt"; then
                    fallback_claude_web "$prompt" "agy ($AGY_OPUS_MODEL, $AGY_EFFORT) failed"
                  fi
                  ;;
                send)
                  target="''${target:-claude}"
                  case "$target" in
                    claude) url="https://claude.ai/new" ;;
                    gpt|chatgpt) url="https://chatgpt.com/?temporary-chat=true" ;;
                    ds|deepseek) url="https://chat.deepseek.com/" ;;
                    pplx|perplexity) url="https://www.perplexity.ai/" ;;
                    *)
                      printf 'ai check send: unknown target: %s (expected claude|gpt|ds|pplx)\n' "$target" >&2
                      exit 1
                      ;;
                  esac
                  clip_set "$prompt"
                  nohup xdg-open "$url" </dev/null >/dev/null 2>&1 &
                  notify "Audit prompt copied & opened $target."
                  ;;
              esac

              if [[ "$used_stage" -eq 1 ]]; then
                clear_stage_file
              fi
            }

            compose_draft() {
              local edit_flag="$1"
              local clip_flag="$2"
              shift 2
              local paths=("$@")

              local used_stage=0
              local parts=()
              local src_idx=1
              local staged=""

              if [[ -s "$STAGE_FILE" ]]; then
                acquire_stage_lock
                staged=$(cat -- "$STAGE_FILE")
                release_stage_lock
                if [[ -n "''${staged//[[:space:]]/}" ]]; then
                  used_stage=1
                  parts+=("$staged")
                  src_idx=$(( $(grep -c '^## Source ' <<< "$staged" || true) + 1 ))
                fi
              fi

              local p content label
              for p in "''${paths[@]}"; do
                content=$(read_source_arg "$p")
                label=$([[ "$p" == "-" ]] && printf 'stdin' || printf '%s' "$p")
                parts+=("$(format_source_block "$src_idx" "$label" "$content")")
                src_idx=$((src_idx + 1))
              done

              if [[ "$clip_flag" -eq 1 || ( "$used_stage" -eq 0 && ''${#paths[@]} -eq 0 ) ]]; then
                local clip
                clip=$(clip_get)
                if [[ -n "''${clip//[[:space:]]/}" ]]; then
                  if [[ "$used_stage" -eq 0 && ''${#paths[@]} -eq 0 ]]; then
                    parts+=("$clip")
                  else
                    parts+=("$(format_source_block "$src_idx" "clipboard" "$clip")")
                  fi
                fi
              fi

              local draft=""
              if [[ ''${#parts[@]} -gt 0 ]]; then
                draft=$(printf '%s\n' "''${parts[@]}")
              fi

              if [[ -z "''${draft//[[:space:]]/}" ]]; then
                notify "Clipboard & stage buffer are empty — copy a draft, run 'ai check add', or pass paths."
                exit 1
              fi

              if [[ "$edit_flag" -eq 1 ]]; then
                local EDIT_RESULT=""
                edit_in_nvim "$draft" "ai check: edit/combine sources below"
                draft="$EDIT_RESULT"
              fi

              COMPOSE_USED_STAGE="$used_stage"
              COMPOSE_DRAFT="$draft"
            }

            case "$ACTION" in
              add)
                local add_paths=("$@")
                local count_before=0
                local new_blocks=()
                acquire_stage_lock
                if [[ -s "$STAGE_FILE" ]]; then
                  count_before=$(grep -c '^## Source ' "$STAGE_FILE" || true)
                fi
                local idx=$((count_before + 1))
                if [[ ''${#add_paths[@]} -eq 0 ]]; then
                  local clip
                  clip=$(clip_get)
                  if [[ -z "''${clip//[[:space:]]/}" ]]; then
                    release_stage_lock
                    notify "Clipboard is empty — nothing staged."
                    exit 1
                  fi
                  new_blocks+=("$(format_source_block "$idx" "clipboard" "$clip")")
                else
                  local p content label
                  for p in "''${add_paths[@]}"; do
                    content=$(read_source_arg "$p")
                    label=$([[ "$p" == "-" ]] && printf 'stdin' || printf '%s' "$p")
                    new_blocks+=("$(format_source_block "$idx" "$label" "$content")")
                    idx=$((idx + 1))
                  done
                fi
                printf '%s\n' "''${new_blocks[@]}" >> "$STAGE_FILE"
                local total_count size_kb
                total_count=$(grep -c '^## Source ' "$STAGE_FILE" || true)
                size_kb=$(awk -v b="$(wc -c < "$STAGE_FILE")" 'BEGIN { printf "%.1f", b/1024 }')
                release_stage_lock
                notify "Staged ''${total_count} source(s) (''${size_kb} KB) in stage.md"
                ;;
              clear)
                clear_stage_file
                notify "Cleared staged sources (stage.md)."
                ;;
              edit)
                local edit_mode=""
                local edit_target=""
                if [[ $# -gt 0 ]]; then
                  case "$1" in
                    fast|deep|opus)
                      edit_mode="$1"
                      shift
                      ;;
                    send)
                      edit_mode="send"
                      shift
                      if [[ $# -gt 0 && "$1" != -* ]]; then
                        edit_target="$1"
                        shift
                      fi
                      ;;
                  esac
                fi
                local clip_flag=0
                local paths=()
                while [[ $# -gt 0 ]]; do
                  case "$1" in
                    -h|--help) usage_check; exit 0 ;;
                    -c|--clip) clip_flag=1; shift ;;
                    --) shift; paths+=("$@"); break ;;
                    -*) printf 'ai check edit: unknown option: %s\n' "$1" >&2; exit 1 ;;
                    *) paths+=("$1"); shift ;;
                  esac
                done
                local COMPOSE_USED_STAGE=0
                local COMPOSE_DRAFT=""
                compose_draft 1 "$clip_flag" "''${paths[@]}"
                if [[ -z "$edit_mode" ]]; then
                  local pick
                  pick=$(printf '%s\n' \
                    $'fast\tClaude Web (fast)' \
                    $'deep\tagy Claude Opus medium (deep)' \
                    $'pplx\tPerplexity (pplx)' \
                    $'gpt\tChatGPT temporary (gpt)' \
                    $'ds\tDeepSeek (ds)' \
                    $'cancel\tCancel (keep stage)' |
                    fzf --delimiter=$'\t' --with-nth=2 --layout=reverse --border=rounded --height=40% --prompt="Send Target > " |
                    cut -f1 || true)
                  case "$pick" in
                    fast|deep) edit_mode="$pick" ;;
                    pplx|gpt|ds) edit_mode="send"; edit_target="$pick" ;;
                    *) notify "Cancelled — staged sources preserved."; exit 0 ;;
                  esac
                fi
                send_draft "$edit_mode" "$edit_target" "$COMPOSE_DRAFT" "$COMPOSE_USED_STAGE"
                ;;
              fast|deep|opus|send)
                if [[ "$ACTION" == "send" && $# -gt 0 && "$1" != -* && ! -e "$1" ]]; then
                  TARGET="$1"
                  shift
                fi
                local edit_flag=0
                local clip_flag=0
                local paths=()
                while [[ $# -gt 0 ]]; do
                  case "$1" in
                    -h|--help) usage_check; exit 0 ;;
                    -e|--edit) edit_flag=1; shift ;;
                    -c|--clip) clip_flag=1; shift ;;
                    --) shift; paths+=("$@"); break ;;
                    -*) printf 'ai check %s: unknown option: %s\n' "$ACTION" "$1" >&2; exit 1 ;;
                    *) paths+=("$1"); shift ;;
                  esac
                done
                local COMPOSE_USED_STAGE=0
                local COMPOSE_DRAFT=""
                compose_draft "$edit_flag" "$clip_flag" "''${paths[@]}"
                send_draft "$ACTION" "$TARGET" "$COMPOSE_DRAFT" "$COMPOSE_USED_STAGE"
                ;;
              back)
                local back_edit=0
                while [[ $# -gt 0 ]]; do
                  case "$1" in
                    -h|--help) usage_check; exit 0 ;;
                    -e|--edit) back_edit=1; shift ;;
                    *) printf 'ai check back: unknown option: %s\n' "$1" >&2; exit 1 ;;
                  esac
                done
                local audit reconciled
                audit=$(clip_get)
                if [[ -z "''${audit//[[:space:]]/}" ]]; then
                  notify "Clipboard is empty — copy the reviewer reply first."
                  exit 1
                fi
                if [[ "$back_edit" -eq 1 ]]; then
                  local EDIT_RESULT=""
                  edit_in_nvim "$audit" "ai check back: edit reviewer reply below"
                  audit="$EDIT_RESULT"
                fi
                reconciled=$(build_reconcile_prompt "External Web Reviewer" "$audit")
                clip_set "$reconciled"
                notify "Reconciliation prompt copied -> Press Ctrl+V back in AI Studio!"
                ;;
            esac
          }

          cmd_instructions() {
            local print_mode=0
            local targets=()
            while [[ $# -gt 0 ]]; do
              case "$1" in
                -p|--print)
                  print_mode=1
                  shift
                  ;;
                -h|--help)
                  usage_instructions
                  exit 0
                  ;;
                --)
                  shift
                  targets+=("$@")
                  break
                  ;;
                -*)
                  printf 'ai instructions: unknown option: %s\n' "$1" >&2
                  usage_instructions >&2
                  exit 1
                  ;;
                *)
                  targets+=("$1")
                  shift
                  ;;
              esac
            done

            local global_file="''${AISYS_GLOBAL:-$HOME/workspace/nixos/config/gemini/GEMINI.md}"
            if [[ "$print_mode" -eq 1 ]]; then
              exec python3 ${aisysScript} --global "$global_file" -- "''${targets[@]}"
            fi

            local compiled
            compiled=$(python3 ${aisysScript} --global "$global_file" -- "''${targets[@]}")
            printf '%s\n' "$compiled" | wl-copy >/dev/null 2>&1
          }

          cmd_pack() {
            local file_uri_mode=0
            local paths=()
            local extra_flags=()
            while [[ $# -gt 0 ]]; do
              case "$1" in
                -f|--file)
                  file_uri_mode=1
                  shift
                  ;;
                -h|--help)
                  usage_pack
                  exit 0
                  ;;
                --)
                  shift
                  extra_flags+=("$@")
                  break
                  ;;
                -*)
                  printf 'ai pack: unknown option: %s\n' "$1" >&2
                  usage_pack >&2
                  exit 1
                  ;;
                *)
                  paths+=("$1")
                  shift
                  ;;
              esac
            done

            if [[ ''${#paths[@]} -eq 0 ]]; then
              paths=(".")
            fi

            local p
            for p in "''${paths[@]}"; do
              if [[ ! -e "$p" ]]; then
                printf 'ai pack: path not found: %s\n' "$p" >&2
                exit 1
              fi
            done

            local ts raw_dir safe_dir out
            ts=$(date +%Y%m%d-%H%M%S)
            if [[ ''${#paths[@]} -eq 1 && -d "''${paths[0]}" ]]; then
              raw_dir=$(basename -- "$(realpath -- "''${paths[0]}")")
              safe_dir=$(printf '%s' "$raw_dir" | tr -cs 'A-Za-z0-9._-' '-')
              safe_dir="''${safe_dir#-}"
              safe_dir="''${safe_dir%-}"
              : "''${safe_dir:=dir}"
              out="/tmp/ai-pack-''${safe_dir}-''${ts}.md"
            else
              out="/tmp/ai-pack-multi-''${ts}.md"
            fi

            {
              for p in "''${paths[@]}"; do
                if [[ -d "$p" ]]; then
                  fd --hidden --exclude .git --type f --absolute-path . "$p"
                else
                  realpath -- "$p"
                fi
              done
            } | sort -u | repomix --stdin --output "$out" "''${extra_flags[@]}"

            if [[ "$file_uri_mode" -eq 1 ]]; then
              python3 -c 'import pathlib, sys; sys.stdout.write(pathlib.Path(sys.argv[1]).resolve().as_uri() + "\r\n")' "$out" \
                | wl-copy -t text/uri-list >/dev/null 2>&1
              printf 'Packed -> %s (file URI: text/uri-list)\n' "$out"
            else
              wl-copy < "$out" >/dev/null 2>&1
              printf 'Packed -> %s (raw Markdown text)\n' "$out"
            fi
          }

          if [[ $# -eq 0 ]]; then
            usage >&2
            exit 1
          fi

          case "$1" in
            -h|--help)
              usage
              exit 0
              ;;
            check)
              shift
              cmd_check "$@"
              ;;
            instructions)
              shift
              cmd_instructions "$@"
              ;;
            pack)
              shift
              cmd_pack "$@"
              ;;
            *)
              printf 'ai: unknown subcommand: %s\n' "$1" >&2
              usage >&2
              exit 1
              ;;
          esac
        '';
      };
    in
    {
      home.packages = [ ai ];
      home.file = {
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
          ];

          # Terminal sandbox requires absolute paths for global read_file/write_file deny rules
          # (relative paths like `.env` or `data/` cause `sandbox configuration error: non-absolute file path`).
          deny = [
            "read_file(${config.home.homeDirectory}/.ssh)"
            "read_file(${config.home.homeDirectory}/.config/rclone)"
            "read_file(${config.home.homeDirectory}/.config/gh)"
            "read_file(${config.home.homeDirectory}/.config/ai)"
            "read_file(${config.home.homeDirectory}/.config/checkai)"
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
          # TODO(agy >= 1.5.23): add colorScheme = "adaptive"; and drop Ghostty minimum-contrast
          agentMode = "accept-edits";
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
