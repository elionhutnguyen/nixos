# shellcheck shell=bash

usage() {
	cat <<'EOF'
Usage: lid-handler <close|open|-h|--help>

Clamshell-aware lid event handler for Umbriel:
  close  Disable internal display when an external output is enabled; otherwise lock & DPMS-off
  open   Re-enable and DPMS-on the internal display
EOF
}

case "${1:-}" in
-h | --help)
	usage
	exit 0
	;;
close | open)
	action="$1"
	;;
*)
	usage >&2
	exit 1
	;;
esac

flag_file="${XDG_RUNTIME_DIR:-/tmp}/lid-disabled-internal"
outputs_json=$(wlr-randr --json 2>/dev/null || printf '[]')
internal=$(printf '%s\n' "$outputs_json" | jq -r '[.[] | select(.name | startswith("eDP")) | .name][0] // ""')
ext_enabled=$(printf '%s\n' "$outputs_json" | jq -r '[.[] | select((.name | startswith("eDP") | not) and .enabled == true)] | length')
internal_enabled=$(printf '%s\n' "$outputs_json" | jq -r --arg internal "$internal" '[.[] | select(.name == $internal and .enabled == true)] | length')
total_enabled=$(printf '%s\n' "$outputs_json" | jq -r '[.[] | select(.enabled == true)] | length')

case "$action" in
close)
	if ((ext_enabled >= 1)); then
		if [[ -n "$internal" ]] && ((internal_enabled == 1)); then
			wlr-randr --output "$internal" --off || true
			touch "$flag_file"
		fi
	else
		noctalia msg session lock || true
		if [[ -n "$internal" ]]; then
			umbriel msg dpms-off "$internal" || true
		fi
	fi
	;;
open)
	if [[ -n "$internal" ]]; then
		if [[ -f "$flag_file" ]] || ((total_enabled == 0)); then
			rm -f -- "$flag_file"
			wlr-randr --output "$internal" --on || true
			umbriel msg dpms-on "$internal" || true
			display-wake || true
		elif ((internal_enabled == 1)); then
			umbriel msg dpms-on "$internal" || true
			display-wake || true
		fi
	fi
	;;
esac
