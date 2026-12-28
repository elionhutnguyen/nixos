# shellcheck shell=bash

find_gpu_sysfs() {
	local target_vendor="$1" dev vendor cls
	for dev in /sys/bus/pci/devices/*; do
		[[ -r "$dev/vendor" && -r "$dev/class" ]] || continue
		vendor=""
		cls=""
		read -r vendor <"$dev/vendor" || continue
		read -r cls <"$dev/class" || continue
		if [[ "${vendor,,}" == "$target_vendor" && "${cls,,}" == 0x03* ]]; then
			printf '%s\n' "$dev"
			return 0
		fi
	done
	return 1
}

sysfs_to_dri_card() {
	local sysfs="$1" card
	for card in "$sysfs"/drm/card[0-9]*; do
		if [[ -d "$card" ]]; then
			printf '/dev/dri/%s\n' "${card##*/}"
			return 0
		fi
	done
	return 1
}

has_ext_connected() {
	local nv_sysfs="$1" status_file status
	for status_file in "$nv_sysfs"/drm/card*/card*-HDMI-A-*/status "$nv_sysfs"/drm/card*/card*-DP-*/status; do
		if [[ -r "$status_file" ]]; then
			status=""
			read -r status <"$status_file" || true
			if [[ "$status" == "connected" ]]; then
				return 0
			fi
		fi
	done
	return 1
}

nv_sysfs="$(find_gpu_sysfs "0x10de" || true)"
ext_connected=0
if [[ -n "$nv_sysfs" ]]; then
	if has_ext_connected "$nv_sysfs"; then
		ext_connected=1
	elif [[ -x /run/wrappers/bin/sudo && -x /run/current-system/sw/bin/gpu-ctl ]]; then
		/run/wrappers/bin/sudo -n /run/current-system/sw/bin/gpu-ctl probe >/dev/null 2>&1 || true
		sleep 0.3
		if has_ext_connected "$nv_sysfs"; then
			ext_connected=1
		fi
	fi
fi

if ((ext_connected)); then
	nv="$(sysfs_to_dri_card "$nv_sysfs" || true)"
	amd_sysfs="$(find_gpu_sysfs "0x1002" || true)"
	amd=""
	if [[ -n "$amd_sysfs" ]]; then
		amd="$(sysfs_to_dri_card "$amd_sysfs" || true)"
	fi
	if [[ -n "$nv" && -e "$nv" ]]; then
		if [[ -n "$amd" && -e "$amd" && "$amd" != "$nv" ]]; then
			export WLR_DRM_DEVICES="$nv:$amd"
		else
			export WLR_DRM_DEVICES="$nv"
		fi
	fi

	edp_off_pid=""
	# shellcheck disable=SC2329
	cleanup_edp_off() {
		if [[ -n "$edp_off_pid" ]]; then
			kill "$edp_off_pid" 2>/dev/null || true
			wait "$edp_off_pid" 2>/dev/null || true
			edp_off_pid=""
		fi
	}
	trap cleanup_edp_off EXIT INT TERM

	(
		trap - EXIT INT TERM
		for ((i = 0; i < 30; i++)); do
			if systemctl --user is-active --quiet umbriel.service 2>/dev/null; then
				wd=""
				while IFS='=' read -r k v; do
					if [[ "$k" == "WAYLAND_DISPLAY" ]]; then
						wd="$v"
						break
					fi
				done < <(systemctl --user show-environment 2>/dev/null || true)
				if [[ -n "$wd" ]]; then
					outputs_json="$(WAYLAND_DISPLAY="$wd" wlr-randr --json 2>/dev/null || printf '[]')"
					if printf '%s\n' "$outputs_json" | jq -e 'any(.[]; (.name | startswith("eDP") | not) and .enabled == true)' >/dev/null 2>&1; then
						internal="$(printf '%s\n' "$outputs_json" | jq -r '[.[] | select(.name | startswith("eDP")) | .name][0] // ""')"
						if [[ -n "$internal" ]] && WAYLAND_DISPLAY="$wd" wlr-randr --output "$internal" --off >/dev/null 2>&1; then
							break
						fi
					fi
				fi
			fi
			sleep 0.5
		done
	) &
	edp_off_pid=$!
else
	unset WLR_DRM_DEVICES
	printf 'start-umbriel-nvidia: no external HDMI/DP display connected on NVIDIA GPU; falling back to default Umbriel session.\n' >&2
fi

rc=0
"$START_UMBRIEL_BIN" || rc=$?
systemctl --user unset-environment WLR_DRM_DEVICES 2>/dev/null || true
exit "$rc"
