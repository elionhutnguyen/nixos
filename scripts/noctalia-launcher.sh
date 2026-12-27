# shellcheck shell=bash

usage() {
	cat <<'EOF'
Usage:
  noctalia-launcher files
  noctalia-launcher open <raw_line>
  noctalia-launcher web <google|nix> <query...>
EOF
}

case "${1:-}" in
-h | --help)
	usage
	exit 0
	;;
files)
	ignore_file="${XDG_CONFIG_HOME:-$HOME/.config}/noctalia/file-ignore"
	cd "$HOME" || exit
	if [[ -r "$ignore_file" ]]; then
		fd --hidden --follow --max-results 5000 --ignore-file "$ignore_file" --format $'{/}\t~/{}' . 2>/dev/null || true
	else
		fd --hidden --follow --max-results 5000 --format $'{/}\t~/{}' . 2>/dev/null || true
	fi
	;;
open)
	shift
	raw="${1:-}"
	if [[ "$raw" == *$'\t'* ]]; then
		path="${raw#*$'\t'}"
	else
		path="$raw"
	fi
	if [[ "$path" == \~/* ]]; then
		path="$HOME/${path#\~/}"
	fi
	if [[ -z "$path" ]]; then
		exit 0
	fi
	setsid -f xdg-open "$path" </dev/null >/dev/null 2>&1
	;;
web)
	shift
	engine="${1:-}"
	shift || true
	if (($# == 0)); then
		exit 0
	fi
	encoded=$(
		IFS=' '
		printf '%s' "$*" | jq -sRr @uri
	)
	case "$engine" in
	google)
		url="https://www.google.com/search?q=$encoded"
		;;
	nix)
		url="https://search.nixos.org/packages?channel=unstable&query=$encoded"
		;;
	*)
		printf 'noctalia-launcher: unknown engine: %s\n' "$engine" >&2
		usage >&2
		exit 1
		;;
	esac
	setsid -f xdg-open "$url" </dev/null >/dev/null 2>&1
	;;
*)
	printf 'noctalia-launcher: unknown subcommand: %s\n' "${1:-}" >&2
	usage >&2
	exit 1
	;;
esac
