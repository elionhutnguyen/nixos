# shellcheck shell=bash

if [[ "${1:-}" == "-h" || "${1:-}" == "--help" ]]; then
	cat <<'EOF'
Usage: display-wake

Wake any Umbriel output stuck in Enabled: yes + Power: off after DPMS/screen-off.
Exits 0 immediately without flicker when all enabled outputs are already powered on.
EOF
	exit 0
fi

if [[ -x /run/wrappers/bin/sudo && -x /run/current-system/sw/bin/nvidia-drm-probe ]]; then
	/run/wrappers/bin/sudo -n /run/current-system/sw/bin/nvidia-drm-probe >/dev/null 2>&1 || true
	sleep 0.3
fi

umbriel_outputs=$(umbriel outputs 2>/dev/null || true)
if [[ -z "$umbriel_outputs" ]]; then
	exit 0
fi

mapfile -t stuck_outputs < <(
	printf '%s\n' "$umbriel_outputs" | LC_ALL=C awk '
		/^[^[:space:]]/ {
			if (out != "" && (enabled == "yes" || enabled == "true") && power == "off") {
				print out
			}
			out = $1
			sub(/:$/, "", out)
			enabled = ""
			power = ""
			next
		}
		/^[[:space:]]+Enabled:[[:space:]]+/ {
			enabled = tolower($2)
			next
		}
		/^[[:space:]]+Power:[[:space:]]+/ {
			power = tolower($2)
			next
		}
		END {
			if (out != "" && (enabled == "yes" || enabled == "true") && power == "off") {
				print out
			}
		}
	'
)

if ((${#stuck_outputs[@]} == 0)); then
	exit 0
fi

for out in "${stuck_outputs[@]}"; do
	umbriel msg output-toggle "$out" >/dev/null 2>&1 || true
	sleep 0.2
	umbriel msg output-toggle "$out" >/dev/null 2>&1 || true
	umbriel msg dpms-on "$out" >/dev/null 2>&1 || true
done
