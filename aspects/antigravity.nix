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
          python3
          wl-clipboard
          curl
          jq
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
            check <fast|deep|opus|send|back> [target]
                                     Cross-model clipboard verifier for AI drafts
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
          Usage: ai check <fast|deep|opus|send|back> [target]

          Cross-model clipboard verifier for AI drafts.

          Subcommands:
            fast                     Audit clipboard via OpenRouter (with NVIDIA NIM / Claude Web fallback)
            deep                     Audit clipboard via agy Sonnet (fallback: Claude Web)
            opus                     Audit clipboard via agy Opus (fallback: Claude Web)
            send [claude|gpt|ds|pplx]
                                     Copy audit prompt and open target web chat (default: claude)
            back                     Wrap reviewer reply on clipboard in reconciliation prompt

          Options:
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

            if [[ $# -eq 0 ]]; then
              usage_check >&2
              exit 1
            fi

            case "$1" in
              -h|--help)
                usage_check
                exit 0
                ;;
              fast|deep|opus|send|back)
                ;;
              *)
                printf 'ai check: unknown subcommand: %s\n' "$1" >&2
                usage_check >&2
                exit 1
                ;;
            esac

            local ACTION="$1"
            local TARGET="''${2:-}"

            local CONFIG_BASE="''${XDG_CONFIG_HOME:-$HOME/.config}"
            local CONFIG_FILE="$CONFIG_BASE/ai/env"
            if [[ ! -f "$CONFIG_FILE" && -f "$CONFIG_BASE/checkai/env" ]]; then
              CONFIG_FILE="$CONFIG_BASE/checkai/env"
            fi

            OPENROUTER_API_KEY=""
            NVIDIA_API_KEY=""
            NVIDIA_MODEL=""
            AGY_SONNET_MODEL="claude-sonnet-5-5-low"
            AGY_OPUS_MODEL="claude-opus-5-5-low"
            AGY_EFFORT="low"
            if [[ -f "$CONFIG_FILE" ]]; then
              # shellcheck source=/dev/null
              source "$CONFIG_FILE"
            fi

            local LOG_DIR="''${XDG_RUNTIME_DIR:-/tmp}/ai-''${UID}"
            local WORK_DIR="$LOG_DIR/agy_sandbox"
            mkdir -p "$LOG_DIR" "$WORK_DIR"
            chmod 700 "$LOG_DIR" "$WORK_DIR"

            notify() {
              notify-send "ai check" "$1" || true
              printf '[ai check] %s\n' "$1" >&2
            }

            exec 9>"$LOG_DIR/check.lock"
            if ! flock -n 9; then
              notify "Already running — ignoring duplicate trigger."
              exit 0
            fi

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

            read_and_guard_draft() {
              local draft
              draft=$(clip_get)
              if [[ -z "''${draft//[[:space:]]/}" ]]; then
                notify "Clipboard is empty — copy a draft first."
                exit 1
              fi
              if contains_secrets "$draft"; then
                notify "ABORTED: Possible secret/API key/private key detected in clipboard."
                exit 1
              fi
              printf '%s\n' "$draft" > "$LOG_DIR/01_draft.md"
              printf '%s' "$draft"
            }

            run_openrouter() {
              local prompt="$1"
              [[ -n "$OPENROUTER_API_KEY" ]] || return 1
              local payload resp content
              payload=$(jq -n --arg p "$prompt" '{
                models: [
                  "particle-ai/particle-1:free",
                  "nvidia/nemotron-3-ultra-550b-a55b:free",
                  "openrouter/free"
                ],
                messages: [{role: "user", content: $p}],
                temperature: 0.2,
                max_tokens: 4096,
                reasoning: {effort: "low"}
              }')
              resp=$(curl -sS --fail-with-body --max-time 90 \
                -H "Authorization: Bearer $OPENROUTER_API_KEY" \
                -H "Content-Type: application/json" \
                -H "HTTP-Referer: https://localhost/ai" \
                -H "X-Title: ai-check" \
                -d "$payload" \
                "https://openrouter.ai/api/v1/chat/completions" 2>>"$LOG_DIR/last_error.log") || return 1
              content=$(printf '%s' "$resp" | jq -r '.choices[0].message.content // .choices[0].message.reasoning // empty' 2>/dev/null || true)
              [[ -n "$content" ]] || return 1
              local model_used
              model_used=$(printf '%s' "$resp" | jq -r '.model // "OpenRouter"' 2>/dev/null || printf 'OpenRouter')
              handle_result "$model_used" "$content"
            }

            run_nvidia_nim() {
              local prompt="$1"
              [[ -n "$NVIDIA_API_KEY" && -n "$NVIDIA_MODEL" ]] || return 1
              local payload resp content
              payload=$(jq -n --arg m "$NVIDIA_MODEL" --arg p "$prompt" '{
                model: $m,
                messages: [{role: "user", content: $p}],
                temperature: 0.2,
                max_tokens: 2048
              }')
              resp=$(curl -sS --fail-with-body --max-time 60 \
                -H "Authorization: Bearer $NVIDIA_API_KEY" \
                -H "Content-Type: application/json" \
                -d "$payload" \
                "https://integrate.api.nvidia.com/v1/chat/completions" 2>>"$LOG_DIR/last_error.log") || return 1
              content=$(printf '%s' "$resp" | jq -r '.choices[0].message.content // empty' 2>/dev/null || true)
              [[ -n "$content" ]] || return 1
              handle_result "NVIDIA NIM ($NVIDIA_MODEL)" "$content"
            }

            run_agy() {
              local model="$1"
              local label="$2"
              local prompt="$3"
              local reply
              if reply=$(cd "$WORK_DIR" && agy --model "$model" --mode plan --effort "$AGY_EFFORT" --disable-slash-commands --output-format text --print-timeout 90s -p="$prompt" 2>>"$LOG_DIR/last_error.log") && [[ -n "''${reply//[[:space:]]/}" ]]; then
                handle_result "$label" "$reply"
                return 0
              fi
              return 1
            }

            local draft prompt target url audit reconciled
            case "$ACTION" in
              fast)
                draft=$(read_and_guard_draft)
                prompt=$(build_audit_prompt "$draft")
                notify "Auditing via OpenRouter..."
                if run_openrouter "$prompt"; then
                  exit 0
                fi
                if run_nvidia_nim "$prompt"; then
                  exit 0
                fi
                fallback_claude_web "$prompt" "OpenRouter/NIM failed"
                ;;
              deep)
                draft=$(read_and_guard_draft)
                prompt=$(build_audit_prompt "$draft")
                notify "Auditing via agy ($AGY_SONNET_MODEL)..."
                if run_agy "$AGY_SONNET_MODEL" "agy $AGY_SONNET_MODEL" "$prompt"; then
                  exit 0
                fi
                fallback_claude_web "$prompt" "agy ($AGY_SONNET_MODEL) failed"
                ;;
              opus)
                draft=$(read_and_guard_draft)
                prompt=$(build_audit_prompt "$draft")
                notify "Auditing via agy ($AGY_OPUS_MODEL)..."
                if run_agy "$AGY_OPUS_MODEL" "agy $AGY_OPUS_MODEL" "$prompt"; then
                  exit 0
                fi
                fallback_claude_web "$prompt" "agy ($AGY_OPUS_MODEL) failed"
                ;;
              send)
                target="''${TARGET:-claude}"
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
                draft=$(read_and_guard_draft)
                prompt=$(build_audit_prompt "$draft")
                clip_set "$prompt"
                nohup xdg-open "$url" </dev/null >/dev/null 2>&1 &
                notify "Audit prompt copied & opened $target."
                ;;
              back)
                audit=$(clip_get)
                if [[ -z "''${audit//[[:space:]]/}" ]]; then
                  notify "Clipboard is empty — copy the reviewer reply first."
                  exit 1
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
            "command(ai)"
            "command(tokei)"
            "command(xh)"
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
