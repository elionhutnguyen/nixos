# shellcheck shell=bash

usage() {
	cat <<'EOF'
Usage: nvidia-drm-probe [--udev] [-h|--help]

Briefly wake an RTD3-suspended NVIDIA dGPU, trigger DRM connector detection
on its HDMI/DP outputs, and restore runtime power management to auto.
With --udev, skips duplicate triggers within 3 seconds of the last probe.
EOF
}

udev_mode=0
if (($# > 1)); then
	usage >&2
	exit 1
fi
case "${1:-}" in
-h | --help)
	usage
	exit 0
	;;
--udev)
	udev_mode=1
	;;
"") ;;
*)
	usage >&2
	exit 1
	;;
esac

if [[ -w /run ]]; then
	exec 9>/run/nvidia-drm-probe.lock
	if ! flock -n 9; then
		exit 0
	fi
	if ((udev_mode)) && [[ -r /run/nvidia-drm-probe.stamp ]]; then
		last=""
		read -r last </run/nvidia-drm-probe.stamp || true
		if [[ "$last" =~ ^[0-9]+$ ]]; then
			now=$(date +%s)
			if ((now - last < 3)); then
				exit 0
			fi
		fi
	fi
fi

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
	# shellcheck disable=SC2329
	restore_power_control() {
		printf 'auto\n' >"$dev_dir/power/control" 2>/dev/null || true
	}
	trap restore_power_control EXIT INT TERM
	printf 'on\n' >"$dev_dir/power/control"
	sleep 0.1
	for status_file in "$dev_dir"/drm/card*/card*-HDMI-A-*/status "$dev_dir"/drm/card*/card*-DP-*/status; do
		if [[ -w "$status_file" ]]; then
			printf 'detect\n' >"$status_file" || true
		fi
	done
	restore_power_control
	trap - EXIT INT TERM
fi

if [[ -w /run ]]; then
	date +%s >/run/nvidia-drm-probe.stamp || true
fi
