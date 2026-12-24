# shellcheck shell=bash

usage() {
	cat <<'EOF'
Usage: display-wake [--probe] [-h|--help]

Wake any Umbriel output stuck in Enabled: yes + Power: off after DPMS/screen-off.
Exits 0 immediately without flicker or dGPU wake when all enabled outputs are already powered on.
With --probe, runs nvidia-drm-probe before querying outputs.
EOF
}

force_probe=0
if (($# > 1)); then
	usage >&2
	exit 1
fi
case "${1:-}" in
-h | --help)
	usage
	exit 0
	;;
--probe)
	force_probe=1
	;;
"") ;;
*)
	usage >&2
	exit 1
	;;
esac

probe_nvidia() {
	if [[ -x /run/wrappers/bin/sudo && -x /run/current-system/sw/bin/nvidia-drm-probe ]]; then
		/run/wrappers/bin/sudo -n /run/current-system/sw/bin/nvidia-drm-probe >/dev/null 2>&1 || true
		sleep 0.3
	fi
}

if ((force_probe)); then
	probe_nvidia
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

if ((! force_probe)); then
	for out in "${stuck_outputs[@]}"; do
		case "$out" in
		eDP*) ;;
		*)
			probe_nvidia
			break
			;;
		esac
	done
fi

for out in "${stuck_outputs[@]}"; do
	umbriel msg output-toggle "$out" >/dev/null 2>&1 || true
	sleep 0.2
	umbriel msg output-toggle "$out" >/dev/null 2>&1 || true
	umbriel msg dpms-on "$out" >/dev/null 2>&1 || true
done
