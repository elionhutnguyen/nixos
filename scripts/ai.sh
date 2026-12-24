# shellcheck shell=bash

usage() {
	cat <<'EOF'
Usage: ai <check|inst|local|pack> [args...]

Unified AI workflow CLI.

Subcommands:
  check [add|clear|edit|fast|deep|send|back] [args...]
                           Multi-source compose/edit & cross-model verifier (default: deep)
  inst [-p|--print] [core|project|dir|file]...
                           Combine GEMINI.md / Markdown instructions and copy
  local [options] [prompt...]
                           Run on-demand local Ollama task (pipe/presets/picker)
  pack [-f|--file] [-c|--code] [path...] [-- repomix-flags...]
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
  send [claude|gpt|ds|pplx] [-e] [-c] [path...]
                           Copy audit prompt and open target web chat (default: claude)
  back [-e]                Wrap reviewer reply on clipboard in reconciliation prompt

Options:
  -e, --edit               Open combined draft in ${EDITOR:-nvim} before sending
  -c, --clip               Include current clipboard alongside staged/path sources
  -h, --help               Show this help message
EOF
}

usage_inst() {
	cat <<'EOF'
Usage: ai inst [-p|--print] [core|project|dir|file]...

Combine selected GEMINI.md / Markdown files (default: core) in order into
plain system-prompt Markdown and copy to the Wayland clipboard (or print with -p).

Options:
  -p, --print   Print compiled Markdown to stdout without touching clipboard
  -h, --help    Show this help message
EOF
}

usage_pack() {
	cat <<'EOF'
Usage: ai pack [-f|--file] [-c|--code] [path...] [-- repomix-flags...]

Pack directories or files via repomix into /tmp/ai-pack-*.md and copy raw
Markdown text to the Wayland clipboard by default. Includes docs & cheatsheets
by default (respects .gitignore); pass -c/--code to apply .aiignore for
codebase-only packing. Explicitly passed files always bypass .aiignore.

Options:
  -f, --file             Copy a file:// URI list (text/uri-list) instead of raw Markdown text
  -c, --code             Apply .aiignore to pack codebase only (exclude docs & cheatsheets)
  -h, --help             Show this help message
  --                     Forward remaining flags directly to repomix
EOF
}

find_aiignore_root() {
	local dir="$1"
	while true; do
		if [[ -f "$dir/.aiignore" ]]; then
			printf '%s\n' "$dir"
			return 0
		fi
		if [[ -e "$dir/.git" || "$dir" == "/" ]]; then
			return 1
		fi
		dir=$(dirname -- "$dir")
	done
}

pack_paths_to_file() {
	local ignore_aiignore=0
	if [[ "${1:-}" == "--no-aiignore" ]]; then
		ignore_aiignore=1
		shift
	fi
	local out="$1"
	shift
	local paths=()
	local extra_flags=()
	while [[ $# -gt 0 ]]; do
		if [[ "$1" == "--" ]]; then
			shift
			extra_flags=("$@")
			break
		fi
		paths+=("$1")
		shift
	done

	local p abs_p aiignore_root rel_p
	{
		for p in "${paths[@]}"; do
			if [[ -d "$p" ]]; then
				if [[ "$ignore_aiignore" -eq 0 ]]; then
					abs_p=$(realpath -- "$p")
					if aiignore_root=$(find_aiignore_root "$abs_p"); then
						rel_p=$(realpath --relative-to="$aiignore_root" -- "$abs_p")
						(cd "$aiignore_root" && fd --hidden --exclude .git --ignore-file "$aiignore_root/.aiignore" --type f --absolute-path . "$rel_p")
					else
						fd --hidden --exclude .git --type f --absolute-path . "$p"
					fi
				else
					fd --hidden --exclude .git --type f --absolute-path . "$p"
				fi
			else
				realpath -- "$p"
			fi
		done
	} | sort -u | repomix --stdin --output "$out" "${extra_flags[@]}"
}

cmd_check() {
	umask 077

	local ACTION="deep"
	local TARGET=""
	if [[ $# -gt 0 ]]; then
		case "$1" in
		-h | --help)
			usage_check
			exit 0
			;;
		add | clear | edit | fast | deep | send | back)
			ACTION="$1"
			shift
			;;
		-e | --edit | -c | --clip)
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

	local CONFIG_BASE="${XDG_CONFIG_HOME:-$HOME/.config}"
	local CONFIG_FILE="$CONFIG_BASE/ai/env"

	AGY_OPUS_MODEL="claude-opus-5-5-medium"
	AGY_EFFORT="medium"
	if [[ -f "$CONFIG_FILE" ]]; then
		# shellcheck source=/dev/null
		source "$CONFIG_FILE"
	fi

	local LOG_DIR="${XDG_RUNTIME_DIR:-/tmp}/ai-${UID}"
	local WORK_DIR="$LOG_DIR/agy_sandbox"
	local STAGE_FILE="$LOG_DIR/stage.md"
	mkdir -p "$LOG_DIR" "$WORK_DIR"
	chmod 700 "$LOG_DIR" "$WORK_DIR"

	notify() {
		notify-send "ai check" "$1" 8>&- 9>&- || true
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
		printf '%s' "$1" | wl-copy >/dev/null 2>&1 8>&- 9>&-
	}

	contains_secrets() {
		bash "${SECRET_SCAN_SCRIPT}" <<<"$1"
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
		printf '%s\n' "$reply" >"$LOG_DIR/02_audit_reply.md"
		if is_optimal "$reply"; then
			notify "PASS (${label}): STATUS: OPTIMAL — clipboard kept."
			return 0
		fi
		local reconciled
		reconciled=$(build_reconcile_prompt "$label" "$reply")
		clip_set "$reconciled"
		notify "Done (${label}) -> Press Ctrl+V back in AI Studio!"
	}

	fallback_claude_web() {
		local prompt="$1"
		local reason="$2"
		clip_set "$prompt"
		setsid -f xdg-open "https://claude.ai/new" </dev/null >/dev/null 2>&1 9>&-
		notify "${reason} — audit prompt copied & opened Claude Web."
	}

	format_source_block() {
		local idx="$1"
		local label="$2"
		local content="$3"
		printf '## Source %d: %s\n\n%s\n' "$idx" "$label" "$content"
	}

	read_source_arg() {
		local src="$1"
		if [[ "$src" == "-" ]]; then
			cat
		elif [[ -f "$src" ]]; then
			cat -- "$src"
		elif [[ -d "$src" ]]; then
			(
				tmp=$(mktemp "$LOG_DIR/repomix.XXXXXX.md")
				trap 'rm -f -- "$tmp"' EXIT
				pack_paths_to_file "$tmp" "$src" >/dev/null
				cat -- "$tmp"
			)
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
		} >"$edit_file"

		if ! "${EDITOR:-nvim}" "$edit_file"; then
			notify "Edit aborted (:cq) — staged sources preserved."
			exit 0
		fi

		local cleaned
		cleaned=$(sed -e '1,3{/^<!--.*-->$/d;}' "$edit_file")
		if [[ -z "${cleaned//[[:space:]]/}" ]]; then
			notify "Empty buffer — aborted (staged sources preserved)."
			exit 0
		fi
		EDIT_RESULT="$cleaned"
	}

	clear_stage_file() {
		acquire_stage_lock
		: >"$STAGE_FILE"
		release_stage_lock
	}

	run_agy() {
		local model="$1"
		local label="$2"
		local prompt="$3"
		local prompt_bytes reply
		prompt_bytes=$(LC_ALL=C printf '%s' "$prompt" | wc -c)
		if ((prompt_bytes > 100000)); then
			AGY_FAIL_REASON="draft >100KB (${prompt_bytes}B exceeds CLI arg limit)"
			return 1
		fi
		if reply=$(cd "$WORK_DIR" && agy --sandbox --settings '{"allowNonWorkspaceAccess":false,"permissions":{"allow":[],"deny":["read_file(/)","write_file(/)","command(*)","read_url(*)","execute_url(*)","download_url(*)"]}}' --model "$model" --effort "$AGY_EFFORT" --disable-slash-commands --output-format text --print-timeout 90s -p="$prompt" 2>"$LOG_DIR/last_error.log") && [[ -n "${reply//[[:space:]]/}" ]]; then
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

		if [[ -z "${draft//[[:space:]]/}" ]]; then
			notify "Draft is empty — copy text, stage with 'ai check add', or pass a path."
			exit 1
		fi

		acquire_check_lock
		if contains_secrets "$draft"; then
			notify "ABORTED: Possible secret/API key/private key detected."
			exit 1
		fi
		printf '%s\n' "$draft" >"$LOG_DIR/01_draft.md"

		local prompt url AGY_FAIL_REASON=""
		prompt=$(build_audit_prompt "$draft")
		case "$mode" in
		deep)
			notify "Auditing via agy ($AGY_OPUS_MODEL, $AGY_EFFORT)..."
			if ! run_agy "$AGY_OPUS_MODEL" "agy $AGY_OPUS_MODEL ($AGY_EFFORT)" "$prompt"; then
				fallback_claude_web "$prompt" "${AGY_FAIL_REASON:-agy ($AGY_OPUS_MODEL, $AGY_EFFORT) failed}"
			fi
			;;
		send)
			target="${target:-claude}"
			case "$target" in
			claude) url="https://claude.ai/new" ;;
			gpt | chatgpt) url="https://chatgpt.com/?temporary-chat=true" ;;
			ds | deepseek) url="https://chat.deepseek.com/" ;;
			pplx | perplexity) url="https://www.perplexity.ai/" ;;
			*)
				printf 'ai check send: unknown target: %s (expected claude|gpt|ds|pplx)\n' "$target" >&2
				exit 1
				;;
			esac
			clip_set "$prompt"
			setsid -f xdg-open "$url" </dev/null >/dev/null 2>&1 9>&-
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
			if [[ -n "${staged//[[:space:]]/}" ]]; then
				used_stage=1
				parts+=("$staged")
				src_idx=$(($(grep -c '^## Source ' <<<"$staged" || true) + 1))
			fi
		fi

		local p content label
		for p in "${paths[@]}"; do
			content=$(read_source_arg "$p")
			label=$([[ "$p" == "-" ]] && printf 'stdin' || printf '%s' "$p")
			parts+=("$(format_source_block "$src_idx" "$label" "$content")")
			src_idx=$((src_idx + 1))
		done

		if [[ "$clip_flag" -eq 1 || ("$used_stage" -eq 0 && ${#paths[@]} -eq 0) ]]; then
			local clip
			clip=$(clip_get)
			if [[ -n "${clip//[[:space:]]/}" ]]; then
				if [[ "$used_stage" -eq 0 && ${#paths[@]} -eq 0 ]]; then
					parts+=("$clip")
				else
					parts+=("$(format_source_block "$src_idx" "clipboard" "$clip")")
				fi
			fi
		fi

		local draft=""
		if [[ ${#parts[@]} -gt 0 ]]; then
			draft=$(printf '%s\n' "${parts[@]}")
		fi

		if [[ -z "${draft//[[:space:]]/}" ]]; then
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
		local add_paths=()
		while [[ $# -gt 0 ]]; do
			case "$1" in
			-h | --help)
				usage_check
				exit 0
				;;
			--)
				shift
				add_paths+=("$@")
				break
				;;
			-)
				add_paths+=("-")
				shift
				;;
			-*)
				printf 'ai check add: unknown option: %s\n' "$1" >&2
				exit 1
				;;
			*)
				add_paths+=("$1")
				shift
				;;
			esac
		done
		local staged_labels=()
		local staged_contents=()
		if [[ ${#add_paths[@]} -eq 0 ]]; then
			local clip
			clip=$(clip_get)
			if [[ -z "${clip//[[:space:]]/}" ]]; then
				notify "Clipboard is empty — nothing staged."
				exit 1
			fi
			staged_labels+=("clipboard")
			staged_contents+=("$clip")
		else
			local p content label
			for p in "${add_paths[@]}"; do
				content=$(read_source_arg "$p")
				label=$([[ "$p" == "-" ]] && printf 'stdin' || printf '%s' "$p")
				staged_labels+=("$label")
				staged_contents+=("$content")
			done
		fi
		local count_before=0
		local new_blocks=()
		acquire_stage_lock
		if [[ -s "$STAGE_FILE" ]]; then
			count_before=$(grep -c '^## Source ' "$STAGE_FILE" || true)
		fi
		local idx=$((count_before + 1))
		local i
		for ((i = 0; i < ${#staged_labels[@]}; i++)); do
			new_blocks+=("$(format_source_block "$idx" "${staged_labels[$i]}" "${staged_contents[$i]}")")
			idx=$((idx + 1))
		done
		printf '%s\n' "${new_blocks[@]}" >>"$STAGE_FILE"
		local total_count size_kb
		total_count=$(grep -c '^## Source ' "$STAGE_FILE" || true)
		size_kb=$(awk -v b="$(wc -c <"$STAGE_FILE")" 'BEGIN { printf "%.1f", b/1024 }')
		release_stage_lock
		notify "Staged ${total_count} source(s) (${size_kb} KB) in stage.md"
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
			fast)
				edit_mode="send"
				edit_target="claude"
				shift
				;;
			deep)
				edit_mode="deep"
				shift
				;;
			send)
				edit_mode="send"
				shift
				if [[ $# -gt 0 ]]; then
					case "$1" in
					claude | gpt | chatgpt | ds | deepseek | pplx | perplexity)
						edit_target="$1"
						shift
						;;
					esac
				fi
				;;
			esac
		fi
		local clip_flag=0
		local paths=()
		while [[ $# -gt 0 ]]; do
			case "$1" in
			-h | --help)
				usage_check
				exit 0
				;;
			-c | --clip)
				clip_flag=1
				shift
				;;
			--)
				shift
				paths+=("$@")
				break
				;;
			-)
				paths+=("-")
				shift
				;;
			-*)
				printf 'ai check edit: unknown option: %s\n' "$1" >&2
				exit 1
				;;
			*)
				paths+=("$1")
				shift
				;;
			esac
		done
		local COMPOSE_USED_STAGE=0
		local COMPOSE_DRAFT=""
		compose_draft 1 "$clip_flag" "${paths[@]}"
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
			fast)
				edit_mode="send"
				edit_target="claude"
				;;
			deep) edit_mode="deep" ;;
			pplx | gpt | ds)
				edit_mode="send"
				edit_target="$pick"
				;;
			*)
				notify "Cancelled — staged sources preserved."
				exit 0
				;;
			esac
		fi
		send_draft "$edit_mode" "$edit_target" "$COMPOSE_DRAFT" "$COMPOSE_USED_STAGE"
		;;
	fast | deep | send)
		if [[ "$ACTION" == "send" && $# -gt 0 ]]; then
			case "$1" in
			claude | gpt | chatgpt | ds | deepseek | pplx | perplexity)
				TARGET="$1"
				shift
				;;
			-*)
				;;
			*)
				if [[ ! -e "$1" ]]; then
					printf 'ai check send: unknown target: %s (expected claude|gpt|ds|pplx)\n' "$1" >&2
					exit 1
				fi
				;;
			esac
		fi
		if [[ "$ACTION" == "fast" ]]; then
			ACTION="send"
			TARGET="claude"
		fi
		local edit_flag=0
		local clip_flag=0
		local paths=()
		while [[ $# -gt 0 ]]; do
			case "$1" in
			-h | --help)
				usage_check
				exit 0
				;;
			-e | --edit)
				edit_flag=1
				shift
				;;
			-c | --clip)
				clip_flag=1
				shift
				;;
			--)
				shift
				paths+=("$@")
				break
				;;
			-)
				paths+=("-")
				shift
				;;
			-*)
				printf 'ai check %s: unknown option: %s\n' "$ACTION" "$1" >&2
				exit 1
				;;
			*)
				paths+=("$1")
				shift
				;;
			esac
		done
		local COMPOSE_USED_STAGE=0
		local COMPOSE_DRAFT=""
		compose_draft "$edit_flag" "$clip_flag" "${paths[@]}"
		send_draft "$ACTION" "$TARGET" "$COMPOSE_DRAFT" "$COMPOSE_USED_STAGE"
		;;
	back)
		local back_edit=0
		while [[ $# -gt 0 ]]; do
			case "$1" in
			-h | --help)
				usage_check
				exit 0
				;;
			-e | --edit)
				back_edit=1
				shift
				;;
			*)
				printf 'ai check back: unknown option: %s\n' "$1" >&2
				exit 1
				;;
			esac
		done
		local audit reconciled
		audit=$(clip_get)
		if [[ -z "${audit//[[:space:]]/}" ]]; then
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

cmd_inst() {
	local print_mode=0
	local targets=()
	while [[ $# -gt 0 ]]; do
		case "$1" in
		-p | --print)
			print_mode=1
			shift
			;;
		-h | --help)
			usage_inst
			exit 0
			;;
		--)
			shift
			targets+=("$@")
			break
			;;
		-*)
			printf 'ai inst: unknown option: %s\n' "$1" >&2
			usage_inst >&2
			exit 1
			;;
		*)
			targets+=("$1")
			shift
			;;
		esac
	done

	local core_file="${AISYS_CORE:-$HOME/workspace/nixos/config/gemini/GEMINI.md}"
	if [[ "$print_mode" -eq 1 ]]; then
		exec python3 "$AISYS_SCRIPT" --core "$core_file" -- "${targets[@]}"
	fi

	if [[ -z "${WAYLAND_DISPLAY:-}" ]]; then
		printf '%s\n' "ai inst: WAYLAND_DISPLAY unset; pass -p/--print to print to stdout" >&2
		exit 1
	fi

	local compiled
	compiled=$(python3 "$AISYS_SCRIPT" --core "$core_file" -- "${targets[@]}")
	printf '%s\n' "$compiled" | wl-copy >/dev/null 2>&1
}

cmd_pack() {
	umask 077
	local file_uri_mode=0
	local code_only=0
	local paths=()
	local extra_flags=()
	while [[ $# -gt 0 ]]; do
		case "$1" in
		-f | --file)
			file_uri_mode=1
			shift
			;;
		-c | --code)
			code_only=1
			shift
			;;
		-h | --help)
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

	if [[ ${#paths[@]} -eq 0 ]]; then
		paths=(".")
	fi

	local p
	for p in "${paths[@]}"; do
		if [[ ! -e "$p" ]]; then
			printf 'ai pack: path not found: %s\n' "$p" >&2
			exit 1
		fi
	done

	local ts raw_dir safe_dir out
	ts=$(date +%Y%m%d-%H%M%S)
	if [[ ${#paths[@]} -eq 1 && -d "${paths[0]}" ]]; then
		raw_dir=$(basename -- "$(realpath -- "${paths[0]}")")
		safe_dir=$(printf '%s' "$raw_dir" | tr -cs 'A-Za-z0-9._-' '-')
		safe_dir="${safe_dir#-}"
		safe_dir="${safe_dir%-}"
		: "${safe_dir:=dir}"
		out=$(mktemp "/tmp/ai-pack-${safe_dir}-${ts}-XXXXXX.md")
	else
		out=$(mktemp "/tmp/ai-pack-multi-${ts}-XXXXXX.md")
	fi

	if [[ "$code_only" -eq 1 ]]; then
		pack_paths_to_file "$out" "${paths[@]}" -- "${extra_flags[@]}"
	else
		pack_paths_to_file --no-aiignore "$out" "${paths[@]}" -- "${extra_flags[@]}"
	fi

	if [[ -z "${WAYLAND_DISPLAY:-}" ]]; then
		printf 'Packed -> %s (headless: skipped clipboard)\n' "$out"
		return 0
	fi

	if [[ "$file_uri_mode" -eq 1 ]]; then
		python3 -c 'import pathlib, sys; sys.stdout.write(pathlib.Path(sys.argv[1]).resolve().as_uri() + "\r\n")' "$out" |
			wl-copy -t text/uri-list >/dev/null 2>&1
		printf 'Packed -> %s (file URI: text/uri-list)\n' "$out"
		if [[ -n "${WAYLAND_DISPLAY:-}" ]]; then
			notify-send -u low "ai pack" "Copied file URI: $(basename -- "$out")" || true
		fi
	else
		wl-copy <"$out" >/dev/null 2>&1
		printf 'Packed -> %s (raw Markdown text)\n' "$out"
		if [[ -n "${WAYLAND_DISPLAY:-}" ]]; then
			notify-send -u low "ai pack" "Copied Markdown: $(basename -- "$out")" || true
		fi
	fi
}

usage_local() {
	cat <<'EOF'
Usage: ai local [options] [prompt...]

Run a local Ollama task using the shared RTD3-safe ollama-warm window.
Prints ONLY the clean answer to stdout; stats go to stderr.

Presets (auto-pull Wayland clipboard if no stdin, -i, or inline prompt):
  -t, --tr <en|vi|zh>    Translate (zh = Traditional Chinese zh-TW)
  -s, --sum              Concise 3-6 bullet summary
  -p, --polish           Polish grammar/clarity (clean replacement text only)
  -e, --explain          Concise technical explanation
  -g, --cmd              Output ONE exact Linux/NixOS shell command only

Inputs & Output:
  -i, --in <path>        Include file or repomix-packed directory (repeatable)
  -c, --clip             Include Wayland clipboard text
  -y, --copy             Copy reply to Wayland clipboard (when WAYLAND_DISPLAY is set)
  -l, --force            Allow running on battery power (default: AC-only)
  -m, --model <name>     Override model (default: ${LOCAL_WORKER_MODEL:-qwen3:8b})
      --think            Enable thinking tokens (default: false)
      --pick             Interactive fzf menu (auto-copies & opens pager)
  -h, --help             Show this help message
EOF
}

cmd_local() {
	local preset="" tr_lang="" copy_out=0 include_clip=0 force_bat=0 think=0 pick_mode=0
	local model="${LOCAL_WORKER_MODEL:-qwen3:8b}"
	local inputs=()
	local prompt_args=()

	while (($# > 0)); do
		case "$1" in
		-h | --help)
			usage_local
			return 0
			;;
		-t | --tr)
			if (($# < 2)); then
				printf 'ai local: %s requires <en|vi|zh>\n' "$1" >&2
				return 1
			fi
			preset="tr"
			tr_lang="${2,,}"
			shift 2
			;;
		-s | --sum)
			preset="sum"
			shift
			;;
		-p | --polish)
			preset="polish"
			shift
			;;
		-e | --explain)
			preset="explain"
			shift
			;;
		-g | --cmd)
			preset="cmd"
			shift
			;;
		-i | --in)
			if (($# < 2)); then
				printf 'ai local: %s requires <path>\n' "$1" >&2
				return 1
			fi
			inputs+=("$2")
			shift 2
			;;
		-c | --clip)
			include_clip=1
			shift
			;;
		-y | --copy)
			copy_out=1
			shift
			;;
		-l | --force)
			force_bat=1
			shift
			;;
		-m | --model)
			if (($# < 2)); then
				printf 'ai local: %s requires <model>\n' "$1" >&2
				return 1
			fi
			model="$2"
			shift 2
			;;
		--think)
			think=1
			shift
			;;
		--pick)
			pick_mode=1
			shift
			;;
		--)
			shift
			prompt_args+=("$@")
			break
			;;
		-*)
			printf 'ai local: unknown option: %s\n' "$1" >&2
			usage_local >&2
			return 1
			;;
		*)
			prompt_args+=("$1")
			shift
			;;
		esac
	done

	is_on_battery_local() {
		local status_file status
		for status_file in /sys/class/power_supply/BAT*/status; do
			[[ -r "$status_file" ]] || continue
			IFS= read -r status <"$status_file" || continue
			status="${status#"${status%%[![:space:]]*}"}"
			status="${status%"${status##*[![:space:]]}"}"
			if [[ "${status,,}" == "discharging" ]]; then
				return 0
			fi
		done
		return 1
	}

	if ((! force_bat)) && is_on_battery_local; then
		printf 'ai local: on battery power (pass -l/--force to override and wake the dGPU).\n' >&2
		return 1
	fi

	local custom_prompt=""
	if ((${#prompt_args[@]} > 0)); then
		custom_prompt="${prompt_args[*]}"
	fi

	if ((pick_mode)); then
		local pick
		pick=$(printf '%s\n' \
			$'tr:en\tTranslate -> EN' \
			$'tr:vi\tTranslate -> VI' \
			$'tr:zh\tTranslate -> ZH-TW' \
			$'sum\tSummarize' \
			$'polish\tPolish prose' \
			$'explain\tExplain' \
			$'cmd\tShell command' \
			$'custom\tCustom prompt...' |
			fzf --delimiter=$'\t' --with-nth=2 --layout=reverse --border=rounded --height=50% --prompt="Local AI > " |
			cut -f1 || true)
		case "$pick" in
		tr:en)
			preset="tr"
			tr_lang="en"
			;;
		tr:vi)
			preset="tr"
			tr_lang="vi"
			;;
		tr:zh)
			preset="tr"
			tr_lang="zh"
			;;
		sum | polish | explain | cmd)
			preset="$pick"
			;;
		custom)
			if ! read -r -p "Prompt > " custom_prompt || [[ -z "${custom_prompt//[[:space:]]/}" ]]; then
				return 0
			fi
			;;
		*)
			return 0
			;;
		esac
		if ((${#inputs[@]} == 0)); then
			include_clip=1
		fi
		copy_out=1
	fi

	local instruction=""
	case "$preset" in
	tr)
		case "$tr_lang" in
		en) instruction="Translate the text below into natural, accurate English. Preserve formatting and technical terms. Output the translation only." ;;
		vi) instruction="Translate the text below into natural, accurate Vietnamese. Preserve formatting and technical terms. Output the translation only." ;;
		zh | zh-tw | zh_tw) instruction="Translate the text below into natural, accurate Traditional Chinese (zh-TW). Preserve formatting and technical terms. Output the translation only." ;;
		*)
			printf 'ai local: unknown translation target: %s (expected en|vi|zh)\n' "$tr_lang" >&2
			return 1
			;;
		esac
		;;
	sum) instruction="Summarize the content below in 3-6 concise bullet points. Output the bullets only." ;;
	polish) instruction="Polish the grammar, clarity, and flow of the text below for academic/professional prose while preserving meaning and formatting. Output the clean replacement text only." ;;
	explain) instruction="Give a concise, accurate technical explanation of the error, log, code, or command below." ;;
	cmd) instruction="Output ONE exact Linux/NixOS shell command only for the request below. No markdown code fences, no preamble, no explanation." ;;
	"")
		if [[ -n "$custom_prompt" ]]; then
			instruction="$custom_prompt"
		else
			printf 'ai local: provide a prompt, a preset (-t/-s/-p/-e/-g), or --pick.\n' >&2
			usage_local >&2
			return 1
		fi
		;;
	esac

	local stdin_text=""
	if [[ ! -t 0 ]]; then
		stdin_text=$(cat)
	fi

	if [[ -n "$preset" && -z "$stdin_text" && ${#inputs[@]} -eq 0 && -z "$custom_prompt" ]]; then
		include_clip=1
	fi

	local parts=("$instruction")
	if [[ -n "$preset" && -n "$custom_prompt" ]]; then
		parts+=("Additional note: $custom_prompt")
	fi

	local p content tmp_pack log_dir
	log_dir="${XDG_RUNTIME_DIR:-/tmp}/ai-${UID}"
	mkdir -p "$log_dir"
	chmod 700 "$log_dir"

	for p in "${inputs[@]}"; do
		if [[ -f "$p" ]]; then
			content=$(cat -- "$p")
		elif [[ -d "$p" ]]; then
			tmp_pack=$(mktemp "$log_dir/local-pack.XXXXXX.md")
			pack_paths_to_file "$tmp_pack" "$p" >/dev/null
			content=$(cat -- "$tmp_pack")
			rm -f -- "$tmp_pack"
		else
			printf 'ai local: path not found: %s\n' "$p" >&2
			return 1
		fi
		parts+=($'\n'"--- Input: $p ---"$'\n'"$content")
	done

	if [[ -n "$stdin_text" ]]; then
		parts+=($'\n'"--- Stdin ---"$'\n'"$stdin_text")
	fi

	if ((include_clip)); then
		if [[ -z "${WAYLAND_DISPLAY:-}" ]]; then
			printf 'ai local: WAYLAND_DISPLAY unset; cannot read clipboard.\n' >&2
			return 1
		fi
		local clip_text
		clip_text=$(wl-paste -n --type text 2>/dev/null || true)
		if [[ -n "${clip_text//[[:space:]]/}" ]]; then
			parts+=($'\n'"--- Clipboard ---"$'\n'"$clip_text")
		fi
	fi

	local num_ctx="${LOCAL_WORKER_NUM_CTX:-16384}"
	if [[ ! "$num_ctx" =~ ^[0-9]+$ ]] || ((num_ctx < 2048)); then
		num_ctx=16384
	fi
	local max_chars=$((num_ctx * 2))
	if ((max_chars > 36000)); then
		max_chars=36000
	fi
	local num_predict=$((num_ctx / 4))
	if ((num_predict > 4096)); then
		num_predict=4096
	fi

	local combined
	combined=$(printf '%s\n' "${parts[@]}")
	if ((${#combined} > max_chars)); then
		printf 'ai local: input truncated from %d to %d chars (num_ctx=%d).\n' "${#combined}" "$max_chars" "$num_ctx" >&2
		combined="${combined:0:$max_chars}"
	fi

	if ! command -v ollama-warm >/dev/null 2>&1; then
		printf 'ai local: ollama-warm not found in PATH.\n' >&2
		return 1
	fi
	if ! ollama-warm ensure; then
		printf 'ai local: failed to start local Ollama via ollama-warm.\n' >&2
		return 1
	fi

	local warm_state_dir="${XDG_RUNTIME_DIR:-/tmp}/ollama-warm-${UID}"
	mkdir -p "$warm_state_dir"
	chmod 700 "$warm_state_dir"
	local warm_inflight_lock="$warm_state_dir/inflight.lock"

	release_local_lock() {
		ollama-warm touch >/dev/null 2>&1 || true
		exec 9>&- || true
	}
	trap release_local_lock RETURN INT TERM

	local think_json="false"
	if ((think)); then
		think_json="true"
	fi

	local payload body http_code
	payload=$(jq -n \
		--arg model "$model" \
		--arg content "$combined" \
		--argjson think "$think_json" \
		--argjson num_ctx "$num_ctx" \
		--argjson num_predict "$num_predict" \
		'{model: $model, messages: [{role: "user", content: $content}], stream: false, think: $think, options: {num_ctx: $num_ctx, num_predict: $num_predict, temperature: 0.1}}')

	exec 9>"$warm_inflight_lock"
	flock -s 9
	body=$(curl -sS --max-time 180 -w '\n%{http_code}' \
		-H 'Content-Type: application/json' \
		-d "$payload" \
		http://127.0.0.1:11434/api/chat) || {
			printf 'ai local: request to Ollama failed.\n' >&2
			return 1
		}
	http_code="${body##*$'\n'}"
	body="${body%$'\n'*}"
	if [[ "$http_code" == "400" && "${body,,}" == *"think"* ]]; then
		payload=$(printf '%s' "$payload" | jq 'del(.think)')
		body=$(curl -sS --max-time 180 -w '\n%{http_code}' \
			-H 'Content-Type: application/json' \
			-d "$payload" \
			http://127.0.0.1:11434/api/chat) || {
				printf 'ai local: retry request to Ollama failed.\n' >&2
				return 1
			}
		http_code="${body##*$'\n'}"
		body="${body%$'\n'*}"
	fi

	if [[ "$http_code" != "200" ]]; then
		printf 'ai local: Ollama error (HTTP %s): %s\n' "$http_code" "$body" >&2
		return 1
	fi

	local reply stats
	reply=$(printf '%s' "$body" | jq -r '.message.content // empty')
	if ((! think)); then
		reply=$(printf '%s' "$reply" | python3 -c 'import re, sys; t = sys.stdin.read(); sys.stdout.write(re.sub(r"^\s*(?:<think>)?.*?</think>\s*", "", t, count=1, flags=re.DOTALL).strip())')
	fi
	stats=$(printf '%s' "$body" | jq -r --arg fallback "$model" '
		"[ai local: model=\(.model // $fallback), prompt_tok=\(.prompt_eval_count // 0), eval_tok=\(.eval_count // 0), tok/s=\(if (.eval_duration // 0) > 0 then (((.eval_count // 0) / (.eval_duration / 1e9)) * 10 | round / 10) else 0 end)]"
	')

	if ((copy_out)) && [[ -n "${WAYLAND_DISPLAY:-}" ]]; then
		printf '%s' "$reply" | wl-copy >/dev/null 2>&1 || true
		notify-send -u low "ai local" "Copied reply to clipboard." >/dev/null 2>&1 || true
	fi

	printf '%s\n' "$stats" >&2
	if ((pick_mode)); then
		if command -v bat >/dev/null 2>&1; then
			printf '%s\n' "$reply" | bat -p --paging=always --language=md
		else
			printf '%s\n' "$reply" | less -RFX
		fi
	else
		printf '%s\n' "$reply"
	fi
}

if [[ $# -eq 0 ]]; then
	usage >&2
	exit 1
fi

case "$1" in
-h | --help)
	usage
	exit 0
	;;
check)
	shift
	cmd_check "$@"
	;;
inst)
	shift
	cmd_inst "$@"
	;;
local)
	shift
	cmd_local "$@"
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
