# shellcheck shell=bash

LID_FLAG="${XDG_RUNTIME_DIR:-/tmp}/lid-disabled-internal"

usage() {
	cat <<'EOF'
Usage:
  display-ctl [mode] [extend|external|mirror|laptop] [keep|sdr|hdr|safe-1080p]
  display-ctl [mode] <sdr|hdr|safe-1080p|status>
  display-ctl wake [--probe]
  display-ctl lid <close|open>
  display-ctl -h | --help

Interactive 2-step fzf picker (Layout -> Signal) opens when no argument is given.
EOF
}

notify_err() {
	printf 'display-ctl: %s\n' "$1" >&2
	notify-send -u normal "Display Mode" "$1" >/dev/null 2>&1 || true
}

notify_ok() {
	notify-send -u low "Display Mode" "$1" >/dev/null 2>&1 || true
}

probe_nvidia() {
	if [[ -x /run/wrappers/bin/sudo && -x /run/current-system/sw/bin/gpu-ctl ]]; then
		/run/wrappers/bin/sudo -n /run/current-system/sw/bin/gpu-ctl probe >/dev/null 2>&1 || true
		sleep "${1:-0.3}"
	fi
}

scan_outputs() {
	outputs_json=$(wlr-randr --json 2>/dev/null || printf '[]')
	mapfile -t all_outputs < <(printf '%s\n' "$outputs_json" | jq -r '.[].name')
	internal=""
	ext_list=()
	for out in "${all_outputs[@]}"; do
		case "$out" in
		eDP*) internal="$out" ;;
		*) ext_list+=("$out") ;;
		esac
	done
}

is_output_enabled() {
	local name="$1" json="$2"
	[[ $(printf '%s\n' "$json" | jq -r --arg name "$name" '[.[] | select(.name == $name and .enabled == true)] | length') == "1" ]]
}

ensure_enabled() {
	local name="$1" json="$2"
	if [[ -n "$name" ]] && ! is_output_enabled "$name" "$json"; then
		wlr-randr --output "$name" --on
	fi
}

cmd_wake() {
	local force_probe=0
	if (($# > 1)); then
		usage >&2
		exit 1
	fi
	case "${1:-}" in
	-h | --help)
		usage
		exit 0
		;;
	--probe) force_probe=1 ;;
	"") ;;
	*)
		usage >&2
		exit 1
		;;
	esac

	((force_probe)) && probe_nvidia 0.3

	local umbriel_outputs
	umbriel_outputs=$(umbriel outputs 2>/dev/null || true)
	[[ -n "$umbriel_outputs" ]] || exit 0

	local -a stuck_outputs=()
	mapfile -t stuck_outputs < <(
		printf '%s\n' "$umbriel_outputs" | LC_ALL=C awk '
			/^[^[:space:]]/ {
				if (out != "" && (enabled == "yes" || enabled == "true") && power == "off") print out
				out = $1; sub(/:$/, "", out); enabled = ""; power = ""; next
			}
			/^[[:space:]]+Enabled:[[:space:]]+/ { enabled = tolower($2); next }
			/^[[:space:]]+Power:[[:space:]]+/ { power = tolower($2); next }
			END {
				if (out != "" && (enabled == "yes" || enabled == "true") && power == "off") print out
			}
		'
	)
	((${#stuck_outputs[@]} > 0)) || exit 0

	local out
	if ((! force_probe)); then
		for out in "${stuck_outputs[@]}"; do
			case "$out" in
			eDP*) ;;
			*)
				probe_nvidia 0.3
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
}

is_on_battery() {
	local f s
	for f in /sys/class/power_supply/BAT*/status; do
		[[ -r "$f" ]] || continue
		s=""
		read -r s <"$f" || continue
		[[ "${s,,}" == "discharging" ]] && return 0
	done
	return 1
}

has_ext_connector() {
	local f s
	for f in /sys/class/drm/card*-HDMI-A-*/status /sys/class/drm/card*-DP-*/status; do
		[[ -r "$f" ]] || continue
		s=""
		read -r s <"$f" || continue
		[[ "$s" == "connected" ]] && return 0
	done
	return 1
}

cmd_lid() {
	local action="${1:-}"
	case "$action" in
	-h | --help)
		usage
		exit 0
		;;
	close | open) ;;
	*)
		usage >&2
		exit 1
		;;
	esac

	local outputs_json internal ext_enabled internal_enabled total_enabled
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
				touch "$LID_FLAG"
			fi
		else
			if is_on_battery && ! has_ext_connector; then
				exit 0
			fi
			noctalia msg session lock || true
			[[ -n "$internal" ]] && { umbriel msg dpms-off "$internal" || true; }
		fi
		;;
	open)
		if [[ -n "$internal" ]]; then
			if [[ -f "$LID_FLAG" ]] || ((total_enabled == 0)); then
				rm -f -- "$LID_FLAG"
				wlr-randr --output "$internal" --on || true
				umbriel msg dpms-on "$internal" || true
				cmd_wake || true
			elif ((internal_enabled == 1)); then
				umbriel msg dpms-on "$internal" || true
				cmd_wake || true
			fi
		fi
		;;
	esac
}

cmd_mode() {
	if [[ "${1:-}" == "-h" || "${1:-}" == "--help" ]]; then
		usage
		exit 0
	fi
	if [[ -z "${WAYLAND_DISPLAY:-}" ]]; then
		notify_err "No Wayland display detected (WAYLAND_DISPLAY unset)."
		exit 1
	fi

	local profile_file="${XDG_CONFIG_HOME:-$HOME/.config}/umbriel/display-profile.toml"
	local current_profile="" first_line
	if [[ -r "$profile_file" ]]; then
		first_line=$(head -n 1 "$profile_file" || true)
		[[ "$first_line" == "# profile: "* ]] && current_profile="${first_line#\# profile: }"
	fi

	local outputs_json internal
	local -a all_outputs=() ext_list=()
	scan_outputs

	local should_probe_nvidia=0
	if (($# == 0)); then
		should_probe_nvidia=1
	else
		case "${1:-}" in
		extend | external | mirror | sdr | hdr | safe-1080p) should_probe_nvidia=1 ;;
		esac
	fi
	if ((should_probe_nvidia && ${#ext_list[@]} == 0)); then
		probe_nvidia 0.5
		scan_outputs
	fi

	local int_display="${internal:-none}"
	local ext_primary="${ext_list[0]:-}"
	local ext_display="none" ext
	if ((${#ext_list[@]} > 0)); then
		ext_display=""
		for ext in "${ext_list[@]}"; do
			ext_display+="${ext_display:+, }$ext"
		done
	fi

	local ext_config_name="" ext_live_mode="" ext_live_hdr=""
	local mode_max="" mode_hdmi_sdr="" mode_hdmi_hdr=""
	if [[ -n "$ext_primary" ]]; then
		local umbriel_outputs
		umbriel_outputs=$(umbriel outputs 2>/dev/null || true)
		if [[ -n "$umbriel_outputs" ]]; then
			local -a umbriel_info=()
			mapfile -t umbriel_info < <(
				printf '%s\n' "$umbriel_outputs" | LC_ALL=C awk -v target="$ext_primary" '
					BEGIN { in_target = 0; cfg_name = ""; live_mode = ""; live_hdr = ""; count = 0; max_px = -1 }
					/^[^[:space:]]/ { tok = $1; sub(/:$/, "", tok); in_target = (tok == target); next }
					!in_target { next }
					/^[[:space:]]+Config name:[[:space:]]+"/ {
						line = $0; sub(/^[[:space:]]+Config name:[[:space:]]+"/, "", line); sub(/"[[:space:]]*$/, "", line); cfg_name = line; next
					}
					/^[[:space:]]+HDR:[[:space:]]+/ {
						line = $0; sub(/^[[:space:]]+HDR:[[:space:]]+/, "", line); sub(/[[:space:]]+$/, "", line); live_hdr = line; next
					}
					/^[[:space:]]+[0-9]+x[0-9]+[[:space:]]+@[[:space:]]+[0-9]+(\.[0-9]+)?[[:space:]]+Hz/ {
						if (match($0, /([0-9]+)x([0-9]+)[[:space:]]+@[[:space:]]+([0-9]+(\.[0-9]+)?)[[:space:]]+Hz/, m)) {
							w = m[1] + 0; h = m[2] + 0; hz_str = m[3]; hz = hz_str + 0; px = w * h; mode = w "x" h "@" hz_str
							if (index($0, "current)") > 0) live_mode = w "x" h " @ " hz_str " Hz"
							count++; mode_px[count] = px; mode_hz_val[count] = hz; mode_str[count] = mode
							if (px > max_px) max_px = px
						}
					}
					END {
						if (cfg_name == "") cfg_name = target
						best_max_hz = -1; best_max = ""; best_sdr_hz = -1; best_sdr = ""
						best_100_hz = -1; best_100 = ""; best_120_hz = -1; best_120 = ""; best_60_hz = -1; best_60 = ""
						for (i = 1; i <= count; i++) {
							if (mode_px[i] != max_px) continue
							hz = mode_hz_val[i]; ms = mode_str[i]
							if (hz > best_max_hz) { best_max_hz = hz; best_max = ms }
							if (hz <= 145 && hz > best_sdr_hz) { best_sdr_hz = hz; best_sdr = ms }
							if (hz >= 95 && hz <= 105 && hz > best_100_hz) { best_100_hz = hz; best_100 = ms }
							if (hz >= 115 && hz <= 125 && hz > best_120_hz) { best_120_hz = hz; best_120 = ms }
							if (hz >= 55 && hz <= 65 && hz > best_60_hz) { best_60_hz = hz; best_60 = ms }
						}
						if (best_sdr == "") best_sdr = best_max
						best_hdr = (best_100 != "") ? best_100 : ((best_120 != "") ? best_120 : ((best_60 != "") ? best_60 : best_max))
						printf "%s\n%s\n%s\n%s\n%s\n%s\n", cfg_name, live_mode, live_hdr, best_max, best_sdr, best_hdr
					}
				'
			)
			ext_config_name="${umbriel_info[0]:-$ext_primary}"
			ext_live_mode="${umbriel_info[1]:-}"
			ext_live_hdr="${umbriel_info[2]:-}"
			mode_max="${umbriel_info[3]:-}"
			mode_hdmi_sdr="${umbriel_info[4]:-}"
			mode_hdmi_hdr="${umbriel_info[5]:-}"
		else
			ext_config_name="$ext_primary"
		fi
	fi

	local sdr_mode sdr_bits hdr_mode hdr_bits
	case "$ext_primary" in
	DP-*)
		sdr_mode="$mode_max"
		sdr_bits=10
		hdr_mode="$mode_max"
		hdr_bits=10
		;;
	*)
		sdr_mode="$mode_hdmi_sdr"
		sdr_bits=8
		hdr_mode="$mode_hdmi_hdr"
		hdr_bits=10
		;;
	esac

	mode_hz() {
		[[ -n "$1" ]] || {
			printf '?'
			return
		}
		LC_ALL=C awk -v hz="${1#*@}" 'BEGIN { printf "%.0f", hz + 0 }'
	}
	kill_mirror() { pkill -x wl-mirror >/dev/null 2>&1 || true; }

	apply_profile() {
		local profile_name="$1" required_mode="$2" body="$3"
		if [[ -z "$ext_primary" ]]; then
			notify_err "No external display detected for $profile_name."
			exit 1
		fi
		if [[ -z "$required_mode" ]]; then
			notify_err "External display ($ext_config_name) does not advertise a mode for $profile_name."
			exit 1
		fi
		local escaped_name="${ext_config_name//\\/\\\\}"
		escaped_name="${escaped_name//\"/\\\"}"
		local profile_dir tmp_file
		profile_dir=$(dirname "$profile_file")
		mkdir -p "$profile_dir"
		tmp_file=$(mktemp "$profile_dir/.display-profile.XXXXXX")
		{
			printf '# profile: %s\n' "$profile_name"
			printf '[output."%s"]\n' "$escaped_name"
			printf '%s\n' "$body"
		} >"$tmp_file"
		chmod 644 "$tmp_file"
		mv -f "$tmp_file" "$profile_file"
		if ! umbriel msg config-reload >/dev/null 2>&1; then
			notify_err "Saved $profile_name, but failed to reload Umbriel config."
			exit 1
		fi
		did_config_reload=1
	}

	apply_signal() {
		case "$1" in
		"" | keep) signal_label="" ;;
		safe-1080p)
			if [[ -z "$ext_primary" ]]; then
				notify_err "No external display detected for Safe 1080p60."
				exit 1
			fi
			kill_mirror
			if [[ -e "$profile_file" ]]; then
				rm -f -- "$profile_file"
				umbriel msg config-reload >/dev/null 2>&1 && sleep 0.3 || true
			fi
			if ! wlr-randr --output "$ext_primary" --on --mode 1920x1080@60 >/dev/null 2>&1 &&
				! wlr-randr --output "$ext_primary" --on --mode 1920x1080 >/dev/null 2>&1; then
				notify_err "Failed to set 1920x1080 on $ext_primary."
				exit 1
			fi
			signal_label="Safe 1080p60"
			;;
		sdr)
			apply_profile "sdr" "$sdr_mode" \
				$'mode = "'"$sdr_mode"$'"\nbit_depth = '"$sdr_bits"$'\nhdr = "off"\nvrr = "fullscreen"\nscale = 1.0\ncyclic_workspaces = true'
			signal_label="SDR ($(mode_hz "$sdr_mode") Hz · ${sdr_bits}-bit)"
			;;
		hdr)
			apply_profile "hdr" "$hdr_mode" \
				$'mode = "'"$hdr_mode"$'"\nbit_depth = '"$hdr_bits"$'\nhdr = "on"\nsdr_transfer = "gamma22"\nsdr_white = 203\ndirect_scanout = false\nvrr = "fullscreen"\nscale = 1.0\ncyclic_workspaces = true'
			signal_label="HDR ($(mode_hz "$hdr_mode") Hz · ${hdr_bits}-bit)"
			;;
		*)
			notify_err "Unknown signal: $1"
			usage >&2
			exit 1
			;;
		esac
	}

	validate_layout() {
		case "$1" in
		extend) ;;
		mirror)
			if ((${#ext_list[@]} == 0)) || [[ -z "$internal" ]]; then
				notify_err "Mirror requires both an internal and an external display."
				exit 1
			fi
			;;
		external)
			if ((${#ext_list[@]} == 0)); then
				notify_err "No external display detected; keeping internal screen on."
				exit 1
			fi
			;;
		laptop)
			if [[ -z "$internal" ]]; then
				notify_err "No internal display detected; keeping current displays on."
				exit 1
			fi
			;;
		*)
			notify_err "Unknown layout: $1"
			usage >&2
			exit 1
			;;
		esac
	}

	apply_layout() {
		local live_json
		rm -f -- "$LID_FLAG"
		live_json=$(wlr-randr --json 2>/dev/null || printf '[]')
		kill_mirror
		case "$1" in
		extend)
			ensure_enabled "$internal" "$live_json"
			for ext in "${ext_list[@]}"; do ensure_enabled "$ext" "$live_json"; done
			cmd_wake || true
			layout_label="Extend"
			;;
		mirror)
			ensure_enabled "$internal" "$live_json"
			for ext in "${ext_list[@]}"; do ensure_enabled "$ext" "$live_json"; done
			cmd_wake || true
			setsid -f wl-mirror --fullscreen-output "$ext_primary" "$internal" </dev/null >/dev/null 2>&1
			layout_label="Mirror"
			;;
		external)
			for ext in "${ext_list[@]}"; do ensure_enabled "$ext" "$live_json"; done
			cmd_wake || true
			[[ -n "$internal" ]] && wlr-randr --output "$internal" --off
			layout_label="External Only"
			;;
		laptop)
			ensure_enabled "$internal" "$live_json"
			for ext in "${ext_list[@]}"; do wlr-randr --output "$ext" --off; done
			layout_label="Laptop Only"
			;;
		esac
	}

	pick_fzf() {
		local prompt="$1" header="$2"
		shift 2
		printf '%s\n' "$@" |
			fzf --delimiter=$'\t' --with-nth=2 --layout=reverse --border=rounded --height=100% \
				--prompt="$prompt" --header="$header" |
			cut -f1 || true
	}

	local layout="" signal="" signal_label="" layout_label="" did_config_reload=0

	if (($# == 0)); then
		local header="Internal: $int_display | External: ${ext_config_name:-$ext_display}"
		[[ -n "$ext_live_mode" ]] && header+=" ($ext_live_mode${ext_live_hdr:+, HDR: $ext_live_hdr})"
		[[ -n "$current_profile" ]] && header+=" | Saved: $current_profile"
		local -a layout_rows=(
			$'extend\tLayout    | Extend (Laptop + External)'
			$'external\tLayout    | External Only (Desk / Gaming — keep lid open for cooling)'
			$'mirror\tLayout    | Mirror — Presentation / Projector (wl-mirror)'
			$'laptop\tLayout    | Laptop Only (Disable external output)'
		)
		layout=$(pick_fzf "Step 1/2 Layout > " "$header" "${layout_rows[@]}")
		[[ -n "$layout" ]] || exit 0
		validate_layout "$layout"
		if [[ "$layout" != "laptop" ]]; then
			local sdr_hz hdr_hz
			sdr_hz=$(mode_hz "$sdr_mode")
			hdr_hz=$(mode_hz "$hdr_mode")
			local -a signal_rows=(
				$'keep\tSignal    | Keep Current Signal (no change)'
				$'safe-1080p\tSignal    | Safe 1080p60 (Projector / Compatibility)'
				$'sdr\tSignal    | SDR ('"$sdr_hz"' Hz · '"$sdr_bits"'-bit · Direct Scanout)'
				$'hdr\tSignal    | HDR ('"$hdr_hz"' Hz · '"$hdr_bits"'-bit · Always-On HDR)'
			)
			signal=$(pick_fzf "Step 2/2 Signal > " "$header | Layout: $layout" "${signal_rows[@]}")
			[[ -n "$signal" ]] || exit 0
		fi
	elif (($# == 1)); then
		case "$1" in
		status)
			printf 'Compositor:  Umbriel\nInternal:    %s\nExternal:    %s\nConfig name: %s\nLive mode:   %s\nLive HDR:    %s\nTargets:     sdr=%s (%s-bit) | hdr=%s (%s-bit)\nProfile:     %s\n' \
				"$int_display" "$ext_display" "${ext_config_name:-none}" \
				"${ext_live_mode:-n/a}" "${ext_live_hdr:-n/a}" \
				"${sdr_mode:-n/a}" "$sdr_bits" "${hdr_mode:-n/a}" "$hdr_bits" \
				"${current_profile:-none}"
			exit 0
			;;
		extend | external | mirror | laptop)
			layout="$1"
			validate_layout "$layout"
			;;
		sdr | hdr | safe-1080p) signal="$1" ;;
		*)
			notify_err "Unknown mode: $1"
			usage >&2
			exit 1
			;;
		esac
	elif (($# == 2)); then
		layout="$1"
		signal="$2"
		validate_layout "$layout"
	else
		usage >&2
		exit 1
	fi

	if [[ "$layout" == "extend" || "$layout" == "external" || "$layout" == "mirror" ]] &&
		[[ -n "$signal" && "$signal" != "keep" ]] &&
		[[ -n "$ext_primary" ]] &&
		! is_output_enabled "$ext_primary" "$outputs_json"; then
		wlr-randr --output "$ext_primary" --on
		sleep 0.2
	fi
	[[ -n "$signal" && "$signal" != "keep" ]] && apply_signal "$signal"
	((did_config_reload)) && [[ -n "$layout" ]] && sleep 0.3
	[[ -n "$layout" ]] && apply_layout "$layout"

	if [[ -n "$layout_label" && -n "$signal_label" ]]; then
		notify_ok "Display: $layout_label · $signal_label"
	elif [[ -n "$layout_label" ]]; then
		notify_ok "Display: $layout_label"
	elif [[ -n "$signal_label" ]]; then
		notify_ok "Display: $signal_label"
	fi
}

case "${1:-}" in
-h | --help)
	usage
	exit 0
	;;
mode)
	shift
	cmd_mode "$@"
	;;
wake)
	shift
	cmd_wake "$@"
	;;
lid)
	shift
	cmd_lid "$@"
	;;
*)
	cmd_mode "$@"
	;;
esac
