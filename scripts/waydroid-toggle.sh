# shellcheck shell=bash

usage() {
	cat <<'EOF'
Usage: waydroid-toggle [-h|--help]

Toggle Waydroid: stop the running session, or launch the Android UI on demand.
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

status=$(waydroid status 2>/dev/null || true)
if [[ "$status" == *"Session:"*"RUNNING"* ]]; then
	waydroid session stop
	notify-send -u low "Waydroid" "Session stopped."
else
	setsid -f waydroid show-full-ui </dev/null >/dev/null 2>&1
	notify-send -u low "Waydroid" "Starting Android UI..."
fi
