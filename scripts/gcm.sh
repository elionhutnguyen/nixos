# shellcheck shell=bash

usage() {
	cat <<'EOF'
Usage: gcm [-l|--local] [-w|--web] [-n|--no-open] [-c|--copy] [-a|--apply] [-y|--yes] [-h|--help]

Default: uses socket-activated Ollama (${GCM_LOCAL_MODEL:-qwen3:8b}) on AC power with
automatic fallback to Gemini Web if on battery or local generation fails.

Options:
  -l, --local     Force local Ollama even on battery
  -w, --web       Force Gemini Web clipboard + browser flow
  -n, --no-open   Copy prompt without launching browser
  -c, --copy      Copy prompt (and open browser unless -n), then exit
  -a, --apply     Skip prompt generation; read commit message from clipboard
  -y, --yes       Skip [Y/e/r/n] confirmation prompt when committing
  -h, --help      Show this help message
EOF
}

force_local=0
force_web=0
no_open=0
copy_only=0
apply_only=0
auto_yes=0
while (($# > 0)); do
	case "$1" in
	-l | --local) force_local=1 ;;
	-w | --web) force_web=1 ;;
	-n | --no-open) no_open=1 ;;
	-c | --copy) copy_only=1 ;;
	-a | --apply) apply_only=1 ;;
	-y | --yes) auto_yes=1 ;;
	-h | --help)
		usage
		exit 0
		;;
	*)
		printf 'gcm: unknown option: %s\n' "$1" >&2
		usage >&2
		exit 1
		;;
	esac
	shift
done

if ((force_local && (force_web || copy_only))); then
	printf '%s\n' "gcm: -l/--local cannot be combined with -w/--web or -c/--copy" >&2
	exit 1
fi

git rev-parse --is-inside-work-tree >/dev/null 2>&1 || {
	printf '%s\n' "gcm: not inside a Git repository" >&2
	exit 1
}
git diff --staged --quiet && {
	printf '%s\n' "gcm: no staged changes (run 'git add' first)" >&2
	exit 1
}

config_file="${XDG_CONFIG_HOME:-$HOME/.config}/ai/env"
# shellcheck source=/dev/null
[[ -f "$config_file" ]] && source "$config_file"
url="${GCM_URL:-https://gemini.google.com/app}"

require_wayland() {
	if [[ -z "${WAYLAND_DISPLAY:-}" ]]; then
		printf '%s\n' "gcm: no Wayland display detected (WAYLAND_DISPLAY unset)" >&2
		exit 1
	fi
}

is_on_battery() {
	local f s
	for f in /sys/class/power_supply/BAT*/status; do
		[[ -r "$f" ]] || continue
		s=""
		read -r s <"$f" || continue
		[[ "${s,,}" == "discharging" ]] && return 0
	done
	return 1
}

strip_outer_and_fences() {
	printf '%s\n' "$1" | awk '
		{ lines[NR] = $0 }
		END {
			start = 1; end = NR
			while (start <= end && lines[start] ~ /^[[:space:]]*$/) start++
			found_end = 0
			for (j = start; j <= end; j++) {
				if (lines[j] ~ /<\/think>/) {
					sub(/^.*<\/think>[[:space:]]*/, "", lines[j])
					start = (lines[j] ~ /^[[:space:]]*$/) ? j + 1 : j
					found_end = 1; break
				}
			}
			if (!found_end && start <= end && lines[start] ~ /^[[:space:]]*<think>/) start = end + 1
			while (start <= end && lines[start] ~ /^[[:space:]]*$/) start++
			while (end >= start && lines[end] ~ /^[[:space:]]*$/) end--
			if (start <= end && lines[start] ~ /^[[:space:]]*```/) start++
			if (end >= start && lines[end] ~ /^[[:space:]]*```[[:space:]]*$/) end--
			while (start <= end && lines[start] ~ /^[[:space:]]*$/) start++
			while (end >= start && lines[end] ~ /^[[:space:]]*$/) end--
			for (i = start; i <= end; i++) print lines[i]
		}
	'
}

ollama_chat() {
	local model="$1" num_ctx="$2" prompt="$3"
	local payload resp http_code body
	payload=$(jq -n --arg m "$model" --arg p "$prompt" --argjson ctx "$num_ctx" \
		'{model:$m,messages:[{role:"user",content:$p}],stream:false,think:false,options:{num_ctx:$ctx,temperature:0.1}}')
	resp=$(curl -sS --max-time 180 -w '\n%{http_code}' -H 'Content-Type: application/json' \
		-d "$payload" http://127.0.0.1:11434/api/chat 2>/dev/null) || return 1
	http_code="${resp##*$'\n'}"
	body="${resp%$'\n'*}"
	if [[ "$http_code" == "400" && "${body,,}" == *"think"* ]]; then
		payload=$(printf '%s' "$payload" | jq 'del(.think)')
		resp=$(curl -sS --max-time 180 -w '\n%{http_code}' -H 'Content-Type: application/json' \
			-d "$payload" http://127.0.0.1:11434/api/chat 2>/dev/null) || return 1
		http_code="${resp##*$'\n'}"
		body="${resp%$'\n'*}"
	fi
	[[ "$http_code" == "200" ]] || return 1
	printf '%s' "$body" | jq -r '.message.content // empty'
}

confirm_commit() {
	local msg="$1" reply
	printf '%s\n' "$msg"
	if ((auto_yes)); then
		git commit -m "$msg"
		exit 0
	fi
	if ! read -r -p "Commit with this message? [Y/e/r/n] " reply; then
		printf '\n%s\n' "gcm: aborted" >&2
		exit 1
	fi
	case "$reply" in
	"" | [Yy])
		git commit -m "$msg"
		exit 0
		;;
	[Ee])
		git commit -e -m "$msg"
		exit 0
		;;
	[Rr]) return 1 ;;
	*)
		printf '%s\n' "gcm: aborted" >&2
		exit 1
		;;
	esac
}

prompt_trimmed=""
if ((! apply_only)); then
	stat=$(git diff --staged --stat)
	full_diff=$(git diff --staged -- ':(top,exclude)flake.lock' ':(top,exclude)uv.lock' ':(top,exclude)package-lock.json' || true)
	if printf '%s\n%s\n' "$stat" "$full_diff" | bash "$SECRET_SCAN_SCRIPT"; then
		printf '%s\n' "gcm: possible secret/API key/private key detected in staged changes; aborting" >&2
		exit 1
	fi
	gcm_num_ctx="${GCM_NUM_CTX:-${LOCAL_WORKER_NUM_CTX:-8192}}"
	if [[ ! "$gcm_num_ctx" =~ ^[0-9]+$ ]] || ((gcm_num_ctx < 2048)); then
		gcm_num_ctx=8192
	fi
	max_diff_chars=$((gcm_num_ctx * 2))
	((max_diff_chars > 16000)) && max_diff_chars=16000
	diff="${full_diff:0:$max_diff_chars}"
	prompt="Output ONLY a raw Conventional Commit message for the staged Git diff below (no markdown code fences, no preamble or explanation).

Rules:
- First line: type(scope): summary <=72 chars (imperative mood, lowercase, no trailing period; scope optional).
- Valid types: feat, fix, refactor, docs, chore, style, test, perf, build, ci.
- Optional body (only for non-trivial changes): blank line followed by 2-4 '-' bullets explaining why.
- Output plain text only.

Staged files:
$stat

Staged diff (lockfiles excluded, truncated to ${max_diff_chars} chars):
$diff"
	prompt_trimmed=$(strip_outer_and_fences "$prompt")

	if ((force_local || (! copy_only && ! no_open && ! force_web))); then
		if ((! force_local)) && is_on_battery; then
			printf '%s\n' "gcm: on battery; falling back to Gemini Web" >&2
		else
			local_model="${GCM_LOCAL_MODEL:-qwen3:8b}"
			while true; do
				if ! raw_msg=$(ollama_chat "$local_model" "$gcm_num_ctx" "$prompt"); then
					if ((force_local)); then
						printf '%s\n' "gcm: local generation failed" >&2
						exit 1
					fi
					printf '%s\n' "gcm: local generation failed; falling back to Gemini Web" >&2
					break
				fi
				msg=$(strip_outer_and_fences "$raw_msg")
				if [[ -z "$msg" ]]; then
					if ((force_local)); then
						printf '%s\n' "gcm: local model returned an empty commit message" >&2
						exit 1
					fi
					printf '%s\n' "gcm: local model returned empty message; falling back to Gemini Web" >&2
					break
				fi
				confirm_commit "$msg" || continue
			done
		fi
	fi

	require_wayland
	printf '%s' "$prompt" | wl-copy >/dev/null 2>&1
	((! no_open)) && setsid -f xdg-open "$url" </dev/null >/dev/null 2>&1
	if ((copy_only)); then
		if ((no_open)); then
			printf '%s\n' "gcm: prompt copied to clipboard." >&2
		else
			printf '%s\n' "gcm: prompt copied to clipboard and opened $url." >&2
		fi
		exit 0
	fi
fi

require_wayland
need_wait=$((! apply_only))
while true; do
	if ((need_wait)); then
		if ! read -r -p "Paste in Gemini Web, copy reply, then press Enter (or 'q' to abort): " ready; then
			printf '\n%s\n' "gcm: aborted" >&2
			exit 1
		fi
		case "$ready" in [Qq])
			printf '%s\n' "gcm: aborted" >&2
			exit 1
			;;
		esac
	fi
	raw_msg=$(wl-paste -n --type text 2>/dev/null || true)
	msg=$(strip_outer_and_fences "$raw_msg")
	if [[ -z "$msg" || (-n "$prompt_trimmed" && "$msg" == "$prompt_trimmed") || "$msg" == "Output ONLY a raw Conventional Commit message"* ]]; then
		if ((auto_yes)); then
			printf '%s\n' "gcm: clipboard is empty or still contains the prompt; aborting" >&2
			exit 1
		fi
		printf '%s\n' "gcm: clipboard is empty or still contains the prompt; copy Gemini's reply and try again." >&2
		need_wait=1
		continue
	fi
	confirm_commit "$msg" || need_wait=1
done
