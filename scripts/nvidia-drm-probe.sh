# shellcheck shell=bash

usage() {
	cat <<'EOF'
Usage: nvidia-drm-probe [-h|--help]

Briefly wake an RTD3-suspended NVIDIA dGPU, trigger DRM connector detection
on its HDMI/DP outputs, and restore runtime power management to auto.
EOF
}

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

shopt -s nullglob

find_nvidia_dir() {
	local d cls vendor
	for d in /sys/bus/pci/devices/*; do
		[[ -r "$d/vendor" && -r "$d/class" ]] || continue
		cls=$(<"$d/class")
		case "$cls" in
		0x03*)
			vendor=$(<"$d/vendor")
			if [[ "$vendor" == "0x10de" ]]; then
				printf '%s\n' "$d"
				return 0
			fi
			;;
		esac
	done
	return 1
}

if ! dev_dir=$(find_nvidia_dir); then
	exit 0
fi

if [[ -w "$dev_dir/power/control" ]]; then
	printf 'on\n' >"$dev_dir/power/control"
	sleep 0.1
	for status_file in "$dev_dir"/drm/card*/card*-HDMI-A-*/status "$dev_dir"/drm/card*/card*-DP-*/status; do
		if [[ -w "$status_file" ]]; then
			printf 'detect\n' >"$status_file" || true
		fi
	done
	printf 'auto\n' >"$dev_dir/power/control"
fi
