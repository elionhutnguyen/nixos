# shellcheck shell=bash

usage() {
	cat <<'EOF'
Usage: gcm [-l|--local] [-w|--web] [-n|--no-open] [-c|--copy] [-a|--apply] [-y|--yes] [-h|--help]

Default: uses local Ollama (${GCM_LOCAL_MODEL:-qwen3:8b}) on AC power with automatic
fallback to Gemini Web if on battery, ollama is unavailable, or local generation fails.

Options:
  -l, --local     Force local Ollama even on battery (RTD3-safe ephemeral serve)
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
	-l | --local)
		force_local=1
		shift
		;;
	-w | --web)
		force_web=1
		shift
		;;
	-n | --no-open)
		no_open=1
		shift
		;;
	-c | --copy)
		copy_only=1
		shift
		;;
	-a | --apply)
		apply_only=1
		shift
		;;
	-y | --yes)
		auto_yes=1
		shift
		;;
	-h | --help)
		usage
		exit 0
		;;
	*)
		printf '%s\n' "gcm: unknown option: $1" >&2
		usage >&2
		exit 1
		;;
	esac
done

if ((force_local && (force_web || copy_only))); then
	printf '%s\n' "gcm: -l/--local cannot be combined with -w/--web or -c/--copy" >&2
	exit 1
fi

if ! git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
	printf '%s\n' "gcm: not inside a Git repository" >&2
	exit 1
fi

if git diff --staged --quiet; then
	printf '%s\n' "gcm: no staged changes (run 'git add' first)" >&2
	exit 1
fi

config_file="${XDG_CONFIG_HOME:-$HOME/.config}/ai/env"
if [[ -f "$config_file" ]]; then
	# shellcheck source=/dev/null
	source "$config_file"
fi

url="${GCM_URL:-https://gemini.google.com/app}"

is_on_battery() {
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

require_wayland() {
	if [[ -z "${WAYLAND_DISPLAY:-}" ]]; then
		printf '%s\n' "gcm: no Wayland display detected (WAYLAND_DISPLAY unset)" >&2
		exit 1
	fi
}

strip_outer_and_fences() {
	printf '%s\n' "$1" | awk '
		{ lines[NR] = $0 }
		END {
			start = 1
			end = NR
			while (start <= end && lines[start] ~ /^[[:space:]]*$/) start++
			if (start <= end && lines[start] ~ /^[[:space:]]*<think>/) {
				if (lines[start] ~ /<\/think>/) {
					sub(/^[[:space:]]*<think>.*<\/think>[[:space:]]*/, "", lines[start])
					if (lines[start] ~ /^[[:space:]]*$/) start++
				} else {
					found_end = 0
					for (j = start + 1; j <= end; j++) {
						if (lines[j] ~ /<\/think>/) {
							sub(/^.*<\/think>[[:space:]]*/, "", lines[j])
							start = (lines[j] ~ /^[[:space:]]*$/) ? j + 1 : j
							found_end = 1
							break
						}
					}
					if (!found_end) start = end + 1
				}
			}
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

prompt_trimmed=""
if ((! apply_only)); then
	stat=$(git diff --staged --stat)
	full_diff=$(git diff --staged -- ':(top,exclude)flake.lock' ':(top,exclude)uv.lock' ':(top,exclude)package-lock.json' || true)
	if printf '%s\n%s\n' "$stat" "$full_diff" | bash "$SECRET_SCAN_SCRIPT"; then
		printf '%s\n' "gcm: possible secret/API key/private key detected in staged changes; aborting" >&2
		exit 1
	fi
	diff="${full_diff:0:16000}"
	prompt="Output ONLY a raw Conventional Commit message for the staged Git diff below (no markdown code fences, no preamble or explanation).

Rules:
- First line: type(scope): summary <=72 chars (imperative mood, lowercase, no trailing period; scope optional).
- Valid types: feat, fix, refactor, docs, chore, style, test, perf, build, ci.
- Optional body (only for non-trivial changes): blank line followed by 2-4 '-' bullets explaining why.
- Output plain text only.

Staged files:
$stat

Staged diff (lockfiles excluded, truncated to 16KB):
$diff"

	prompt_trimmed=$(strip_outer_and_fences "$prompt")

	if ((force_local || (! copy_only && ! no_open && ! force_web))); then
		try_local=0
		if ((force_local)); then
			try_local=1
		elif is_on_battery; then
			printf '%s\n' "gcm: on battery; falling back to Gemini Web" >&2
		elif ! command -v ollama >/dev/null 2>&1; then
			printf '%s\n' "gcm: ollama not found; falling back to Gemini Web" >&2
		else
			try_local=1
		fi

		if ((try_local)); then
			ollama_pid=""
			cleanup_ollama() {
				if [[ -n "$ollama_pid" ]]; then
					kill "$ollama_pid" 2>/dev/null || true
					wait "$ollama_pid" 2>/dev/null || true
					ollama_pid=""
				fi
			}
			trap cleanup_ollama EXIT INT TERM

			local_ok=1
			if ! curl -fsS --max-time 1 http://127.0.0.1:11434/api/tags >/dev/null 2>&1; then
				if ! command -v ollama >/dev/null 2>&1; then
					printf '%s\n' "gcm: ollama binary not found in PATH" >&2
					exit 1
				fi
				OLLAMA_HOST=127.0.0.1:11434 \
					OLLAMA_MODELS="${OLLAMA_MODELS:-${XDG_DATA_HOME:-$HOME/.local/share}/ollama/models}" \
					OLLAMA_KEEP_ALIVE=1m \
					OLLAMA_FLASH_ATTENTION=1 \
					OLLAMA_KV_CACHE_TYPE=q8_0 \
					OLLAMA_MAX_LOADED_MODELS=1 \
					ollama serve >/dev/null 2>&1 &
				ollama_pid=$!
				ready=0
				for _ in $(seq 1 40); do
					if curl -fsS --max-time 1 http://127.0.0.1:11434/api/tags >/dev/null 2>&1; then
						ready=1
						break
					fi
					if ! kill -0 "$ollama_pid" 2>/dev/null; then
						break
					fi
					sleep 0.25
				done
				if ((! ready)); then
					cleanup_ollama
					if ((force_local)); then
						printf '%s\n' "gcm: failed to start ephemeral ollama serve on 127.0.0.1:11434" >&2
						exit 1
					fi
					printf '%s\n' "gcm: local ollama failed to start; falling back to Gemini Web" >&2
					local_ok=0
				fi
			fi

			if ((local_ok)); then
				local_model="${GCM_LOCAL_MODEL:-qwen3:8b}"
				generate_local() {
					local payload http_code body
					payload=$(jq -n \
						--arg model "$local_model" \
						--arg content "$prompt" \
						'{model: $model, messages: [{role: "user", content: $content}], stream: false, think: false, options: {num_ctx: 8192, temperature: 0.1}}') || return 1
					body=$(curl -sS --max-time 180 -w '\n%{http_code}' \
						-H 'Content-Type: application/json' \
						-d "$payload" \
						http://127.0.0.1:11434/api/chat) || return 1
					http_code="${body##*$'\n'}"
					body="${body%$'\n'*}"
					if [[ "$http_code" == "400" && "${body,,}" == *"think"* ]]; then
						payload=$(printf '%s' "$payload" | jq 'del(.think)') || return 1
						body=$(curl -sS --max-time 180 -w '\n%{http_code}' \
							-H 'Content-Type: application/json' \
							-d "$payload" \
							http://127.0.0.1:11434/api/chat) || return 1
						http_code="${body##*$'\n'}"
						body="${body%$'\n'*}"
					fi
					if [[ "$http_code" != "200" ]]; then
						printf 'gcm: local Ollama error (HTTP %s): %s\n' "$http_code" "$body" >&2
						return 1
					fi
					printf '%s' "$body" | jq -r '.message.content // empty'
				}

				while true; do
					if ! raw_msg=$(generate_local); then
						cleanup_ollama
						if ((force_local)); then
							exit 1
						fi
						printf '%s\n' "gcm: local generation failed; falling back to Gemini Web" >&2
						break
					fi
					msg=$(strip_outer_and_fences "$raw_msg")
					if [[ -z "$msg" ]]; then
						cleanup_ollama
						if ((force_local)); then
							printf '%s\n' "gcm: local model returned an empty commit message" >&2
							exit 1
						fi
						printf '%s\n' "gcm: local model returned empty message; falling back to Gemini Web" >&2
						break
					fi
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
					[Rr])
						continue
						;;
					*)
						printf '%s\n' "gcm: aborted" >&2
						exit 1
						;;
					esac
				done
			fi
		fi
	fi

	require_wayland
	printf '%s' "$prompt" | wl-copy >/dev/null 2>&1

	if ((! no_open)); then
		setsid -f xdg-open "$url" </dev/null >/dev/null 2>&1
	fi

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
		case "$ready" in
		[Qq])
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

	printf '%s\n' "$msg"
	if ((auto_yes)); then
		git commit -m "$msg"
		break
	fi

	if ! read -r -p "Commit with this message? [Y/e/r/n] " reply; then
		printf '\n%s\n' "gcm: aborted" >&2
		exit 1
	fi
	case "$reply" in
	"" | [Yy])
		git commit -m "$msg"
		break
		;;
	[Ee])
		git commit -e -m "$msg"
		break
		;;
	[Rr])
		need_wait=1
		;;
	*)
		printf '%s\n' "gcm: aborted" >&2
		exit 1
		;;
	esac
done
