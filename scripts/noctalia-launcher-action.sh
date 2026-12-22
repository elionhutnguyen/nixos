# shellcheck shell=bash

export PYTHONDONTWRITEBYTECODE=1

usage() {
	cat <<'EOF'
Usage:
  noctalia-launcher-action open <raw_line>
  noctalia-launcher-action web <google|nix> <query...>
EOF
}

case "${1:-}" in
-h | --help)
	usage
	exit 0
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
	encoded=$(python3 -B -c 'import sys, urllib.parse; print(urllib.parse.quote_plus(" ".join(sys.argv[1:])))' "$@")
	case "$engine" in
	google)
		url="https://www.google.com/search?q=$encoded"
		;;
	nix)
		url="https://search.nixos.org/packages?channel=unstable&query=$encoded"
		;;
	*)
		printf 'noctalia-launcher-action: unknown engine: %s\n' "$engine" >&2
		usage >&2
		exit 1
		;;
	esac
	setsid -f xdg-open "$url" </dev/null >/dev/null 2>&1
	;;
*)
	usage >&2
	exit 1
	;;
esac
