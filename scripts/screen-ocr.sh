# shellcheck shell=bash

usage() {
	cat <<'EOF'
Usage: screen-ocr [-h|--help]

Capture a Wayland screen region with slurp + grim, run Tesseract OCR
(eng+chi_tra+vie), trim whitespace, and copy the result to the clipboard.
EOF
}

if (($# > 1)); then
	usage >&2
	exit 1
fi
case "${1:-}" in
-h | --help)
	usage
	exit 0
	;;
"") ;;
*)
	usage >&2
	exit 1
	;;
esac

region=$(slurp 2>/dev/null) || exit 0
if [[ -z "$region" ]]; then
	exit 0
fi

text=$(grim -g "$region" - | tesseract stdin stdout -l eng+chi_tra+vie --psm 6 2>/dev/null || true)
text="${text#"${text%%[![:space:]]*}"}"
text="${text%"${text##*[![:space:]]}"}"

if [[ -z "$text" ]]; then
	notify-send -u normal "Screen OCR" "No text detected."
	exit 0
fi

printf '%s' "$text" | wl-copy
notify-send -u low "Screen OCR" "Copied text to clipboard."
