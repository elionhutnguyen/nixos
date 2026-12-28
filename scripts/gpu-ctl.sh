# shellcheck shell=bash

usage() {
	cat <<'EOF'
Usage:
  gpu-ctl status <igpu|dgpu>
  gpu-ctl probe [--udev]
  gpu-ctl unload
  gpu-ctl -h | --help

Unified RTD3-safe GPU status, DRM connector probe, and shutdown module unload helper.
EOF
}

find_gpu_dir() {
	local target_vendor="$1" d cls vendor
	for d in /sys/bus/pci/devices/*; do
		[[ -r "$d/vendor" && -r "$d/class" ]] || continue
		cls=$(<"$d/class")
		case "$cls" in
		0x03*)
			vendor=$(<"$d/vendor")
			if [[ "$vendor" == "$target_vendor" ]]; then
				printf '%s\n' "$d"
				return 0
			fi
			;;
		esac
	done
	return 1
}

trim() {
	local s="$1"
	s="${s#"${s%%[![:space:]]*}"}"
	s="${s%"${s##*[![:space:]]}"}"
	printf '%s' "$s"
}

read_hwmon_temp() {
	local dev_dir="$1" f raw
	for f in "$dev_dir"/hwmon/hwmon*/temp1_input; do
		if [[ -r "$f" ]]; then
			raw=$(trim "$(cat "$f" 2>/dev/null || true)")
			if [[ "$raw" =~ ^[0-9]+$ ]]; then
				printf '%d°C' "$((raw / 1000))"
				return 0
			fi
		fi
	done
	return 1
}

cmd_status() {
	local dev_dir pct raw_busy busy line mhz min max cur temp raw_status status
	case "${1:-}" in
	igpu)
		if ! dev_dir=$(find_gpu_dir "0x1002"); then
			printf 'n/a\n'
			exit 0
		fi
		pct="n/a"
		if [[ -r "$dev_dir/gpu_busy_percent" ]]; then
			raw_busy=$(cat "$dev_dir/gpu_busy_percent" 2>/dev/null || true)
			busy=$(trim "$raw_busy")
			if [[ "$busy" =~ ^[0-9]+$ ]] && ((busy >= 0 && busy <= 100)); then
				pct="${busy}%"
			fi
		fi
		if [[ "$pct" == "n/a" && -r "$dev_dir/pp_dpm_sclk" ]]; then
			min=""
			max=""
			cur=""
			while IFS= read -r line; do
				if [[ "$line" =~ ([0-9]+)[Mm][Hh][Zz] ]]; then
					mhz="${BASH_REMATCH[1]}"
					if [[ -z "$min" || "$mhz" -lt "$min" ]]; then min="$mhz"; fi
					if [[ -z "$max" || "$mhz" -gt "$max" ]]; then max="$mhz"; fi
					if [[ "$line" == *"*"* ]]; then cur="$mhz"; fi
				fi
			done <"$dev_dir/pp_dpm_sclk"
			if [[ -n "$cur" && -n "$min" && -n "$max" && "$max" -gt "$min" ]]; then
				pct="$(((cur - min) * 100 / (max - min)))%"
			fi
		fi
		temp=$(read_hwmon_temp "$dev_dir" || true)
		if [[ -n "$temp" ]]; then
			printf '%s %s\n' "$pct" "$temp"
		else
			printf '%s\n' "$pct"
		fi
		;;
	dgpu)
		if ! dev_dir=$(find_gpu_dir "0x10de"); then
			printf 'n/a\n'
			exit 0
		fi
		if [[ ! -r "$dev_dir/power/runtime_status" ]]; then
			printf 'n/a\n'
			exit 0
		fi
		raw_status=$(cat "$dev_dir/power/runtime_status" 2>/dev/null || true)
		status=$(trim "$raw_status")
		case "$status" in
		suspended) printf '0%%\n' ;;
		active)
			if command -v nvidia-smi >/dev/null 2>&1; then
				local raw_nv first_line raw_util="" raw_temp="" util temp_int
				raw_nv=$(nvidia-smi --query-gpu=utilization.gpu,temperature.gpu --format=csv,noheader,nounits 2>/dev/null || true)
				first_line="${raw_nv%%$'\n'*}"
				IFS=',' read -r raw_util raw_temp <<<"$first_line" || true
				util=$(trim "$raw_util")
				temp=$(trim "$raw_temp")
				if [[ "$util" =~ ^[0-9]+$ && "$temp" =~ ^[0-9]+(\.[0-9]+)?$ ]]; then
					temp_int=$(LC_ALL=C printf '%.0f' "$temp")
					printf '%s%% %s°C\n' "$util" "$temp_int"
					exit 0
				elif [[ "$util" =~ ^[0-9]+$ ]]; then
					printf '%s%%\n' "$util"
					exit 0
				fi
			fi
			printf 'ON\n'
			;;
		"") printf 'n/a\n' ;;
		*) printf '%s\n' "$status" ;;
		esac
		;;
	*)
		usage >&2
		exit 1
		;;
	esac
}

cmd_probe() {
	local udev_mode=0
	if (($# > 1)); then
		usage >&2
		exit 1
	fi
	case "${1:-}" in
	--udev) udev_mode=1 ;;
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
			local last="" now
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
	local dev_dir status_file
	if ! dev_dir=$(find_gpu_dir "0x10de"); then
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
}

cmd_unload() {
	local -a modules=(nvidia_drm nvidia_modeset nvidia_uvm nvidia)
	local attempt remaining mod
	for attempt in 1 2 3; do
		remaining=0
		for mod in "${modules[@]}"; do
			if [[ -d "/sys/module/$mod" ]]; then
				modprobe -r "$mod" 2>/dev/null || true
			fi
		done
		for mod in "${modules[@]}"; do
			if [[ -d "/sys/module/$mod" ]]; then
				remaining=1
				break
			fi
		done
		if ((remaining == 0)); then
			exit 0
		fi
		if ((attempt < 3)); then
			sleep 0.5
		fi
	done
	exit 0
}

case "${1:-}" in
-h | --help)
	usage
	exit 0
	;;
status)
	shift
	cmd_status "$@"
	;;
probe)
	shift
	cmd_probe "$@"
	;;
unload)
	shift
	cmd_unload "$@"
	;;
*)
	usage >&2
	exit 1
	;;
esac
