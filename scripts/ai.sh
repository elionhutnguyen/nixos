# shellcheck shell=bash

usage() {
	cat <<'EOF'
Usage: ai <check|inst|pack> [args...]

Subcommands:
  check [deep|fast|back] [path...]  Audit draft via agy/Claude Web or reconcile reply
  inst [-p|--print] [target...]     Combine GEMINI.md / Markdown instructions (default: core)
  pack [-f|--file] [-c|--code] [path...] [-- repomix-flags...]
                                    Pack files/folders via repomix into /tmp/ai-pack-*.md
  -h, --help                        Show this help message
EOF
}

clip_get() { wl-paste -n --type text 2>/dev/null || true; }
clip_set() { printf '%s' "$1" | wl-copy >/dev/null 2>&1 9>&-; }
copy_uri() {
	python3 -c 'import pathlib, sys; sys.stdout.write(pathlib.Path(sys.argv[1]).resolve().as_uri() + "\r\n")' "$1" |
		wl-copy -t text/uri-list >/dev/null 2>&1
}

find_aiignore_root() {
	local dir="$1"
	while true; do
		[[ -f "$dir/.aiignore" ]] && {
			printf '%s\n' "$dir"
			return 0
		}
		[[ -e "$dir/.git" || "$dir" == "/" ]] && return 1
		dir=$(dirname -- "$dir")
	done
}

pack_paths_to_file() {
	local ignore_aiignore=0
	[[ "${1:-}" == "--no-aiignore" ]] && {
		ignore_aiignore=1
		shift
	}
	local out="$1"
	shift
	local -a paths=() extra_flags=()
	while (($# > 0)); do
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
				if ((ignore_aiignore == 0)) && abs_p=$(realpath -- "$p") && aiignore_root=$(find_aiignore_root "$abs_p"); then
					rel_p=$(realpath --relative-to="$aiignore_root" -- "$abs_p")
					(cd "$aiignore_root" && fd --hidden --exclude .git --ignore-file "$aiignore_root/.aiignore" --type f --absolute-path . "$rel_p")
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
	local action="deep"
	if (($# > 0)); then
		case "$1" in
		-h | --help)
			usage
			exit 0
			;;
		deep | fast | back)
			action="$1"
			shift
			;;
		-*)
			printf 'ai check: unknown option: %s\n' "$1" >&2
			usage >&2
			exit 1
			;;
		esac
	fi

	local config_file="${XDG_CONFIG_HOME:-$HOME/.config}/ai/env"
	AGY_OPUS_MODEL="claude-opus-5-5-medium"
	AGY_EFFORT="medium"
	# shellcheck source=/dev/null
	[[ -f "$config_file" ]] && source "$config_file"

	local log_dir="${XDG_RUNTIME_DIR:-/tmp}/ai-${UID}"
	local work_dir="$log_dir/agy_sandbox"
	mkdir -p "$log_dir" "$work_dir"
	chmod 700 "$log_dir" "$work_dir"

	notify() {
		notify-send "ai check" "$1" 9>&- || true
		printf '[ai check] %s\n' "$1" >&2
	}
	open_claude_web() { setsid -f xdg-open "https://claude.ai/new" </dev/null >/dev/null 2>&1 9>&-; }
	is_optimal() {
		local cleaned
		cleaned=$(printf '%s' "$1" | tr -d '\r' | sed -e '/^[[:space:]]*$/d' -e 's/^[[:space:]`*#]*//' -e 's/[[:space:]`*.]*$//')
		[[ "$cleaned" == "STATUS: OPTIMAL" ]]
	}
	build_reconcile_prompt() {
		cat <<EOF
An independent peer reviewer ($1) audited your previous draft.
Evaluate every critique below by tagging each point:
- [CONCEDE] — valid issue; accept and fix
- [REBUT] — reviewer is mistaken; explain briefly why
- [UNCERTAIN] — needs verification or user decision

Then end with ONE clean, complete replacement block incorporating all [CONCEDE] fixes.

--- REVIEWER AUDIT ($1) ---
$2
EOF
	}

	if [[ "$action" == "back" ]]; then
		(($# > 0)) && {
			printf 'ai check back: unexpected argument: %s\n' "$1" >&2
			exit 1
		}
		local audit
		audit=$(clip_get)
		[[ -z "${audit//[[:space:]]/}" ]] && {
			notify "Clipboard is empty — copy the reviewer reply first."
			exit 1
		}
		clip_set "$(build_reconcile_prompt "External Web Reviewer" "$audit")"
		notify "Reconciliation prompt copied -> Press Ctrl+V back in AI Studio!"
		return 0
	fi

	local -a paths=()
	while (($# > 0)); do
		case "$1" in
		-h | --help)
			usage
			exit 0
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
			printf 'ai check %s: unknown option: %s\n' "$action" "$1" >&2
			exit 1
			;;
		*)
			paths+=("$1")
			shift
			;;
		esac
	done

	local draft="" p content tmp idx=1
	if ((${#paths[@]} == 0)); then
		draft=$(clip_get)
	else
		for p in "${paths[@]}"; do
			if [[ "$p" == "-" ]]; then
				content=$(cat)
			elif [[ -f "$p" ]]; then
				content=$(cat -- "$p")
			elif [[ -d "$p" ]]; then
				tmp=$(mktemp "$log_dir/repomix.XXXXXX.md")
				pack_paths_to_file "$tmp" "$p" >/dev/null
				content=$(cat -- "$tmp")
				rm -f -- "$tmp"
			else
				printf 'ai check: path not found: %s\n' "$p" >&2
				exit 1
			fi
			draft+="## Source $idx: $([[ "$p" == "-" ]] && printf 'stdin' || printf '%s' "$p")"$'\n\n'"$content"$'\n'
			idx=$((idx + 1))
		done
	fi
	[[ -z "${draft//[[:space:]]/}" ]] && {
		notify "Draft is empty — copy text or pass path(s)."
		exit 1
	}

	exec 9>"$log_dir/check.lock"
	flock -n 9 || {
		notify "Already running — ignoring duplicate trigger."
		exit 0
	}
	bash "${SECRET_SCAN_SCRIPT}" <<<"$draft" && {
		notify "ABORTED: Possible secret/API key/private key detected."
		exit 1
	}
	printf '%s\n' "$draft" >"$log_dir/01_draft.md"

	local prompt label reply prompt_bytes fail_reason=""
	prompt=$(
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
$draft
EOF
	)
	if [[ "$action" == "fast" ]]; then
		clip_set "$prompt"
		open_claude_web
		notify "Audit prompt copied & opened Claude Web."
		return 0
	fi

	label="agy $AGY_OPUS_MODEL ($AGY_EFFORT)"
	notify "Auditing via $label..."
	prompt_bytes=$(LC_ALL=C printf '%s' "$prompt" | wc -c)
	if ((prompt_bytes > 100000)); then
		fail_reason="draft >100KB (${prompt_bytes}B exceeds CLI arg limit)"
	elif reply=$(cd "$work_dir" && agy --sandbox --settings '{"allowNonWorkspaceAccess":false,"permissions":{"allow":[],"deny":["read_file(/)","write_file(/)","command(*)","read_url(*)","execute_url(*)","download_url(*)"]}}' --model "$AGY_OPUS_MODEL" --effort "$AGY_EFFORT" --disable-slash-commands --output-format text --print-timeout 90s -p="$prompt" 2>"$log_dir/last_error.log") && [[ -n "${reply//[[:space:]]/}" ]]; then
		printf '%s\n' "$reply" >"$log_dir/02_audit_reply.md"
		if is_optimal "$reply"; then
			notify "PASS ($label): STATUS: OPTIMAL — clipboard kept."
		else
			clip_set "$(build_reconcile_prompt "$label" "$reply")"
			notify "Done ($label) -> Press Ctrl+V back in AI Studio!"
		fi
		return 0
	else
		fail_reason="$label failed"
	fi
	clip_set "$prompt"
	open_claude_web
	notify "$fail_reason — audit prompt copied & opened Claude Web."
}

cmd_inst() {
	local print_mode=0
	local -a targets=()
	while (($# > 0)); do
		case "$1" in
		-p | --print) print_mode=1 ;;
		-h | --help)
			usage
			exit 0
			;;
		--)
			shift
			targets+=("$@")
			break
			;;
		-*)
			printf 'ai inst: unknown option: %s\n' "$1" >&2
			usage >&2
			exit 1
			;;
		*) targets+=("$1") ;;
		esac
		shift
	done
	((! print_mode)) && [[ -z "${WAYLAND_DISPLAY:-}" ]] && {
		printf '%s\n' "ai inst: WAYLAND_DISPLAY unset; pass -p/--print to print to stdout" >&2
		exit 1
	}

	local core_file="${AISYS_CORE:-$HOME/.gemini/GEMINI.md}" core_real=""
	[[ -f "$core_file" ]] && core_real=$(realpath -- "$core_file")
	((${#targets[@]} == 0)) && targets=("core")

	local t p content base label compiled="" summary="" size_bytes size_kb tokens
	declare -A seen=()
	for t in "${targets[@]}"; do
		if [[ "$t" == "core" && -n "$core_real" ]]; then
			p="$core_real"
		elif [[ -f "$t" ]]; then
			p=$(realpath -- "$t")
		elif [[ -d "$t" && -f "$t/GEMINI.md" ]]; then
			p=$(realpath -- "$t/GEMINI.md")
		elif [[ "$t" != */* && "$t" != "." && "$t" != ".." && -f "$HOME/workspace/$t/GEMINI.md" ]]; then
			p=$(realpath -- "$HOME/workspace/$t/GEMINI.md")
		else
			printf 'ai inst: target not found: %s\n' "$t" >&2
			exit 1
		fi
		[[ -n "${seen[$p]:-}" ]] && continue
		seen["$p"]=1
		content=$(cat -- "$p")
		[[ -z "${content//[[:space:]]/}" ]] && continue
		compiled+="${compiled:+$'\n\n---\n\n'}$content"
		base=$(basename -- "$p")
		if [[ "$p" == "$core_real" ]]; then
			label="core"
		elif [[ "$base" == "GEMINI.md" ]]; then
			label="$(basename -- "$(dirname -- "$p")")/$base"
		else
			label="$base"
		fi
		summary+="${summary:+ + }$label"
	done

	[[ -n "$compiled" ]] && compiled+=$'\n'
	size_bytes=$(LC_ALL=C printf '%s' "$compiled" | wc -c)
	size_kb=$(awk -v b="$size_bytes" 'BEGIN { printf "%.1f", b/1024 }')
	tokens=$(((size_bytes + 2) / 4))
	((tokens < 1)) && tokens=1
	printf 'ai inst: %s — %s KB (~%d tokens)\n' "$summary" "$size_kb" "$tokens" >&2
	if ((print_mode)); then printf '%s' "$compiled"; else clip_set "$compiled"; fi
}

cmd_pack() {
	umask 077
	local file_uri_mode=0 code_only=0
	local -a paths=() extra_flags=()
	while (($# > 0)); do
		case "$1" in
		-f | --file) file_uri_mode=1 ;;
		-c | --code) code_only=1 ;;
		-h | --help)
			usage
			exit 0
			;;
		--)
			shift
			extra_flags+=("$@")
			break
			;;
		-*)
			printf 'ai pack: unknown option: %s\n' "$1" >&2
			usage >&2
			exit 1
			;;
		*) paths+=("$1") ;;
		esac
		shift
	done
	((${#paths[@]} == 0)) && paths=(".")
	local p
	for p in "${paths[@]}"; do
		[[ -e "$p" ]] || {
			printf 'ai pack: path not found: %s\n' "$p" >&2
			exit 1
		}
	done

	local ts safe_dir out bytes size_kb est_tok
	ts=$(date +%Y%m%d-%H%M%S)
	if ((${#paths[@]} == 1)) && [[ -d "${paths[0]}" ]]; then
		safe_dir=$(basename -- "$(realpath -- "${paths[0]}")" | tr -cs 'A-Za-z0-9._-' '-')
		safe_dir="${safe_dir#-}"
		safe_dir="${safe_dir%-}"
		out=$(mktemp "/tmp/ai-pack-${safe_dir:-dir}-${ts}-XXXXXX.md")
	else
		out=$(mktemp "/tmp/ai-pack-multi-${ts}-XXXXXX.md")
	fi

	if ((code_only)); then
		pack_paths_to_file "$out" "${paths[@]}" -- "${extra_flags[@]}"
	else
		pack_paths_to_file --no-aiignore "$out" "${paths[@]}" -- "${extra_flags[@]}"
	fi

	bytes=$(wc -c <"$out")
	size_kb=$(awk -v b="$bytes" 'BEGIN { printf "%.1f", b/1024 }')
	est_tok=$((bytes / 4))
	if [[ -z "${WAYLAND_DISPLAY:-}" ]]; then
		printf 'Packed -> %s (%s KB, ~%d tok; headless: skipped clipboard)\n' "$out" "$size_kb" "$est_tok"
		return 0
	fi
	if ((file_uri_mode)); then
		copy_uri "$out"
		printf 'Packed -> %s (%s KB, ~%d tok; file URI: text/uri-list)\n' "$out" "$size_kb" "$est_tok"
		notify-send -u low "ai pack" "Copied file URI: $(basename -- "$out")" || true
	else
		wl-copy <"$out" >/dev/null 2>&1
		printf 'Packed -> %s (%s KB, ~%d tok; raw Markdown text)\n' "$out" "$size_kb" "$est_tok"
		notify-send -u low "ai pack" "Copied Markdown: $(basename -- "$out")" || true
	fi
}

if (($# == 0)); then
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
