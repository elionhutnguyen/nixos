# shellcheck shell=bash

usage() {
  cat <<'EOF'
Usage: gcm [-n|--no-open] [-c|--copy] [-a|--apply] [-y|--yes] [-h|--help]

Options:
  -n, --no-open   Copy prompt without launching browser
  -c, --copy      Copy prompt (and open browser unless -n), then exit
  -a, --apply     Skip prompt generation; read commit message from clipboard
  -y, --yes       Skip [Y/e/r/n] confirmation prompt when committing
  -h, --help      Show this help message
EOF
}

no_open=0
copy_only=0
apply_only=0
auto_yes=0
while (($# > 0)); do
  case "$1" in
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

if ! git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  printf '%s\n' "gcm: not inside a Git repository" >&2
  exit 1
fi

if git diff --staged --quiet; then
  printf '%s\n' "gcm: no staged changes (run 'git add' first)" >&2
  exit 1
fi

if [[ -z "${WAYLAND_DISPLAY:-}" ]]; then
  printf '%s\n' "gcm: no Wayland display detected (WAYLAND_DISPLAY unset)" >&2
  exit 1
fi

config_file="${XDG_CONFIG_HOME:-$HOME/.config}/ai/env"
if [[ -f "$config_file" ]]; then
  # shellcheck source=/dev/null
  source "$config_file"
fi

url="${GCM_URL:-https://gemini.google.com/app}"

strip_outer_and_fences() {
  printf '%s\n' "$1" | awk '
		{ lines[NR] = $0 }
		END {
			start = 1
			end = NR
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
