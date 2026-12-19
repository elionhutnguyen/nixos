# aspects/desktop.nix
# Aspect: Umbriel + Noctalia v5 + Noctalia Greeter + WezTerm
_: {
  den.aspects.desktop = {
    nixos =
      {
        config,
        lib,
        pkgs,
        ...
      }:
      {
        programs = {
          dconf.enable = true;
          umbriel.enable = true;
          noctalia = {
            enable = true;
            systemd.enable = true;
          };
        };

        hardware.i2c.enable = true;

        environment = {
          systemPackages = [
            pkgs.wl-clipboard
            pkgs.wlr-randr
            pkgs.jq
            pkgs.ddcutil
            pkgs.evtest
            config.services.displayManager.noctalia-greeter.package
          ];
          sessionVariables = {
            NIXOS_OZONE_WL = "1";
          };
        };

        security.pam.services.greetd.enableGnomeKeyring = true;

        services = {
          gnome = {
            gnome-keyring.enable = true;
            gcr-ssh-agent.enable = false;
          };

          displayManager.noctalia-greeter = {
            enable = true;
            passwordlessSyncUsers = [ "elio" ];
            cursorTheme = {
              package = pkgs.bibata-cursors;
              name = "Bibata-Modern-Classic";
            };
            settings = {
              session.default = "umbriel";
              user.default = "elio";
              appearance = {
                scheme = "Catppuccin";
                theme_mode = "dark";
                font_family = "Inter";
              };
              cursor.size = 24;
              keyboard.layout = "us";
              pointer = {
                accel_profile = "flat";
                accel_speed = 0.0;
              };
            };
          };

          # Workaround for NixOS/nixpkgs#582861: export session desktops XDG_DATA_DIRS to greetd
          greetd.settings.default_session.command = lib.mkForce (
            "env XDG_DATA_DIRS=${config.services.displayManager.sessionData.desktops}/share "
            + "${lib.getExe' config.services.displayManager.noctalia-greeter.package "noctalia-greeter-session"} "
            + "${lib.escapeShellArgs config.services.displayManager.noctalia-greeter.extraArgs}"
          );

          # Give Bluetooth keyboards stable symlinks for BongoCat (60-persistent-input.rules skips BT)
          udev.extraRules = ''
            ACTION=="add|change", SUBSYSTEM=="input", KERNEL=="event*", ENV{ID_BUS}=="bluetooth", ENV{ID_INPUT_KEYBOARD}=="1", SYMLINK+="input/by-id/bt-%k-event-kbd"
          '';
        };
      };

    user = {
      extraGroups = [
        "i2c"
        "input"
      ];
    };

    homeManager =
      {
        config,
        lib,
        pkgs,
        ...
      }:
      let
        defaultNoctaliaFileIgnore = pkgs.writeText "noctalia-file-ignore" ''
          .git/
          node_modules/
          .cache/
          .local/share/Trash/
          .local/share/Steam/
          .local/share/waydroid/
          .local/state/
          .cargo/
          .npm/
          .venv/
          __pycache__/
          .mozilla/
          .config/BraveSoftware/
          .nix-defexpr/
          result
          result-*
        '';

        noctaliaFileSearch = pkgs.writeShellApplication {
          name = "noctalia-file-search";
          runtimeInputs = [
            pkgs.fd
            pkgs.coreutils
          ];
          text = ''
            if [[ "''${1:-}" == "-h" || "''${1:-}" == "--help" ]]; then
              cat <<'EOF'
            Usage: noctalia-file-search

            List files and directories under $HOME for Noctalia's Everything Launcher (/f),
            respecting ~/.config/noctalia/file-ignore when present.
            EOF
              exit 0
            fi

            ignore_file="''${XDG_CONFIG_HOME:-$HOME/.config}/noctalia/file-ignore"
            cd "$HOME"
            if [[ -r "$ignore_file" ]]; then
              fd --hidden --follow --max-results 5000 --ignore-file "$ignore_file" --format $'{/}\t~/{}' . 2>/dev/null || true
            else
              fd --hidden --follow --max-results 5000 --format $'{/}\t~/{}' . 2>/dev/null || true
            fi
          '';
        };

        noctaliaLauncherAction = pkgs.writeShellApplication {
          name = "noctalia-launcher-action";
          runtimeInputs = [
            pkgs.python3
            pkgs.xdg-utils
            pkgs.util-linux
            pkgs.coreutils
          ];
          text = ''
            export PYTHONDONTWRITEBYTECODE=1

            usage() {
              cat <<'EOF'
            Usage:
              noctalia-launcher-action open <raw_line>
              noctalia-launcher-action web <google|nix> <query...>
            EOF
            }

            case "''${1:-}" in
              -h|--help)
                usage
                exit 0
                ;;
              open)
                shift
                raw="''${1:-}"
                if [[ "$raw" == *$'\t'* ]]; then
                  path="''${raw#*$'\t'}"
                else
                  path="$raw"
                fi
                if [[ "$path" == \~/* ]]; then
                  path="$HOME/''${path#\~/}"
                fi
                if [[ -z "$path" ]]; then
                  exit 0
                fi
                setsid -f xdg-open "$path" </dev/null >/dev/null 2>&1
                ;;
              web)
                shift
                engine="''${1:-}"
                shift || true
                if (( $# == 0 )); then
                  exit 0
                fi
                encoded=$(python3 -B -c 'import sys, urllib.parse; print(urllib.parse.quote_plus(" ".join(sys.argv[1:])))' "$@")
                case "$engine" in
                  google)
                    url="https://www.google.com/search?q=$encoded"
                    ;;
                  nix)
                    url="https://search.nixos.org/packages?channel=unstable&query=$encoded"
                    ;;
                  *)
                    printf 'noctalia-launcher-action: unknown engine: %s\n' "$engine" >&2
                    usage >&2
                    exit 1
                    ;;
                esac
                setsid -f xdg-open "$url" </dev/null >/dev/null 2>&1
                ;;
              *)
                usage >&2
                exit 1
                ;;
            esac
          '';
        };

        defaultDisplayProfile = pkgs.writeText "display-profile.toml" ''
          # profile: sdr
          [output."Xiaomi Corporation Mi Monitor 5745300001023"]
          mode = "2560x1440@143.981"
          bit_depth = 8
          hdr = "off"
          vrr = "fullscreen"
          scale = 1.0
          cyclic_workspaces = true
        '';

        displayMode = pkgs.writeShellApplication {
          name = "display-mode";
          runtimeInputs = with pkgs; [
            jq
            gawk
            fzf
            wl-mirror
            wlr-randr
            procps
            util-linux
            libnotify
            coreutils
          ];
          text = ''
            usage() {
              cat <<'EOF'
            Usage:
              display-mode
              display-mode <extend|external|mirror|laptop> [keep|sdr|hdr|safe-1080p]
              display-mode <sdr|hdr|safe-1080p|status|-h|--help>

            2-step interactive fzf picker (Layout -> Signal) opens when no argument is given.
            EOF
            }

            if [[ "''${1:-}" == "-h" || "''${1:-}" == "--help" ]]; then
              usage
              exit 0
            fi

            notify_err() {
              printf 'display-mode: %s\n' "$1" >&2
              notify-send -u normal "Display Mode" "$1" >/dev/null 2>&1 || true
            }

            notify_ok() {
              notify-send -u low "Display Mode" "$1" >/dev/null 2>&1 || true
            }

            if [[ -z "''${WAYLAND_DISPLAY:-}" ]]; then
              notify_err "No Wayland display detected (WAYLAND_DISPLAY unset)."
              exit 1
            fi

            profile_file="''${XDG_CONFIG_HOME:-$HOME/.config}/umbriel/display-profile.toml"
            current_profile=""
            if [[ -r "$profile_file" ]]; then
              first_line=$(head -n 1 "$profile_file" || true)
              if [[ "$first_line" == "# profile: "* ]]; then
                current_profile="''${first_line#\# profile: }"
              fi
            fi

            outputs_json=$(wlr-randr --json)
            mapfile -t all_outputs < <(printf '%s\n' "$outputs_json" | jq -r '.[].name')

            internal=""
            ext_list=()
            for out in "''${all_outputs[@]}"; do
              case "$out" in
                eDP*) internal="$out" ;;
                *) ext_list+=("$out") ;;
              esac
            done

            int_display="''${internal:-none}"
            ext_primary="''${ext_list[0]:-}"
            ext_display="none"
            if (( ''${#ext_list[@]} > 0 )); then
              ext_display=""
              for ext in "''${ext_list[@]}"; do
                if [[ -z "$ext_display" ]]; then
                  ext_display="$ext"
                else
                  ext_display="$ext_display, $ext"
                fi
              done
            fi

            ext_config_name=""
            ext_live_mode=""
            ext_live_hdr=""
            mode_max=""
            mode_hdmi_sdr=""
            mode_hdmi_hdr=""

            if [[ -n "$ext_primary" ]]; then
              umbriel_outputs=$(umbriel outputs 2>/dev/null || true)
              if [[ -n "$umbriel_outputs" ]]; then
                mapfile -t umbriel_info < <(
                  printf '%s\n' "$umbriel_outputs" | LC_ALL=C awk -v target="$ext_primary" '
                    BEGIN {
                      in_target = 0
                      cfg_name = ""
                      live_mode = ""
                      live_hdr = ""
                      count = 0
                      max_px = -1
                    }
                    /^[^[:space:]]/ {
                      tok = $1
                      sub(/:$/, "", tok)
                      in_target = (tok == target)
                      next
                    }
                    !in_target { next }
                    /^[[:space:]]+Config name:[[:space:]]+"/ {
                      line = $0
                      sub(/^[[:space:]]+Config name:[[:space:]]+"/, "", line)
                      sub(/"[[:space:]]*$/, "", line)
                      cfg_name = line
                      next
                    }
                    /^[[:space:]]+HDR:[[:space:]]+/ {
                      line = $0
                      sub(/^[[:space:]]+HDR:[[:space:]]+/, "", line)
                      sub(/[[:space:]]+$/, "", line)
                      live_hdr = line
                      next
                    }
                    /^[[:space:]]+[0-9]+x[0-9]+[[:space:]]+@[[:space:]]+[0-9]+(\.[0-9]+)?[[:space:]]+Hz/ {
                      if (match($0, /([0-9]+)x([0-9]+)[[:space:]]+@[[:space:]]+([0-9]+(\.[0-9]+)?)[[:space:]]+Hz/, m)) {
                        w = m[1] + 0
                        h = m[2] + 0
                        hz_str = m[3]
                        hz = hz_str + 0
                        px = w * h
                        mode = w "x" h "@" hz_str
                        if (index($0, "current)") > 0) {
                          live_mode = w "x" h " @ " hz_str " Hz"
                        }
                        count++
                        mode_px[count] = px
                        mode_hz_val[count] = hz
                        mode_str[count] = mode
                        if (px > max_px) max_px = px
                      }
                    }
                    END {
                      if (cfg_name == "") cfg_name = target
                      best_max_hz = -1; best_max = ""
                      best_sdr_hz = -1; best_sdr = ""
                      best_100_hz = -1; best_100 = ""
                      best_120_hz = -1; best_120 = ""
                      best_60_hz = -1; best_60 = ""
                      for (i = 1; i <= count; i++) {
                        if (mode_px[i] != max_px) continue
                        hz = mode_hz_val[i]
                        ms = mode_str[i]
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
                ext_config_name="''${umbriel_info[0]:-$ext_primary}"
                ext_live_mode="''${umbriel_info[1]:-}"
                ext_live_hdr="''${umbriel_info[2]:-}"
                mode_max="''${umbriel_info[3]:-}"
                mode_hdmi_sdr="''${umbriel_info[4]:-}"
                mode_hdmi_hdr="''${umbriel_info[5]:-}"
              else
                ext_config_name="$ext_primary"
              fi
            fi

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
              if [[ -z "$1" ]]; then
                printf '?'
                return
              fi
              LC_ALL=C awk -v hz="''${1#*@}" 'BEGIN { printf "%.0f", hz + 0 }'
            }

            kill_mirror() {
              pkill -x wl-mirror >/dev/null 2>&1 || true
            }

            enable_output() {
              wlr-randr --output "$1" --on
            }

            disable_output() {
              wlr-randr --output "$1" --off
            }

            is_output_enabled() {
              local name="$1"
              local json="$2"
              [[ $(printf '%s\n' "$json" | jq -r --arg name "$name" '[.[] | select(.name == $name and .enabled == true)] | length') == "1" ]]
            }

            apply_profile() {
              local profile_name="$1"
              local required_mode="$2"
              local body="$3"
              local escaped_name profile_dir tmp_file

              if [[ -z "$ext_primary" ]]; then
                notify_err "No external display detected for $profile_name."
                exit 1
              fi
              if [[ -z "$required_mode" ]]; then
                notify_err "External display ($ext_config_name) does not advertise a mode for $profile_name."
                exit 1
              fi

              escaped_name="''${ext_config_name//\\/\\\\}"
              escaped_name="''${escaped_name//\"/\\\"}"

              profile_dir=$(dirname "$profile_file")
              mkdir -p "$profile_dir"
              tmp_file=$(mktemp "$profile_dir/.display-profile.XXXXXX")
              {
                printf '# profile: %s\n' "$profile_name"
                printf '[output."%s"]\n' "$escaped_name"
                printf '%s\n' "$body"
              } > "$tmp_file"
              chmod 644 "$tmp_file"
              mv -f "$tmp_file" "$profile_file"
              if ! umbriel msg config-reload >/dev/null 2>&1; then
                notify_err "Saved $profile_name, but failed to reload Umbriel config."
                exit 1
              fi
              did_config_reload=1
            }

            apply_signal() {
              local sig="$1"
              case "$sig" in
                ""|keep)
                  signal_label=""
                  ;;
                safe-1080p)
                  if [[ -z "$ext_primary" ]]; then
                    notify_err "No external display detected for Safe 1080p60."
                    exit 1
                  fi
                  kill_mirror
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
                  signal_label="SDR ($(mode_hz "$sdr_mode") Hz · ''${sdr_bits}-bit)"
                  ;;
                hdr)
                  apply_profile "hdr" "$hdr_mode" \
                    $'mode = "'"$hdr_mode"$'"\nbit_depth = '"$hdr_bits"$'\nhdr = "on"\nsdr_transfer = "gamma22"\nsdr_white = 203\ndirect_scanout = false\nvrr = "fullscreen"\nscale = 1.0\ncyclic_workspaces = true'
                  signal_label="HDR ($(mode_hz "$hdr_mode") Hz · ''${hdr_bits}-bit)"
                  ;;
                *)
                  notify_err "Unknown signal: $sig"
                  usage >&2
                  exit 1
                  ;;
              esac
            }

            validate_layout() {
              case "$1" in
                extend) ;;
                mirror)
                  if (( ''${#ext_list[@]} == 0 )) || [[ -z "$internal" ]]; then
                    notify_err "Mirror requires both an internal and an external display."
                    exit 1
                  fi
                  ;;
                external)
                  if (( ''${#ext_list[@]} == 0 )); then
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
              rm -f -- "''${XDG_RUNTIME_DIR:-/tmp}/lid-disabled-internal"
              live_json=$(wlr-randr --json 2>/dev/null || printf '[]')
              case "$1" in
                extend)
                  kill_mirror
                  if [[ -n "$internal" ]] && ! is_output_enabled "$internal" "$live_json"; then
                    enable_output "$internal"
                  fi
                  if (( ''${#ext_list[@]} > 0 )); then
                    for ext in "''${ext_list[@]}"; do
                      if ! is_output_enabled "$ext" "$live_json"; then
                        enable_output "$ext"
                      fi
                    done
                  fi
                  layout_label="Extend"
                  ;;
                mirror)
                  kill_mirror
                  if ! is_output_enabled "$internal" "$live_json"; then
                    enable_output "$internal"
                  fi
                  for ext in "''${ext_list[@]}"; do
                    if ! is_output_enabled "$ext" "$live_json"; then
                      enable_output "$ext"
                    fi
                  done
                  setsid -f wl-mirror --fullscreen-output "$ext_primary" "$internal" </dev/null >/dev/null 2>&1
                  layout_label="Mirror"
                  ;;
                external)
                  kill_mirror
                  for ext in "''${ext_list[@]}"; do
                    if ! is_output_enabled "$ext" "$live_json"; then
                      enable_output "$ext"
                    fi
                  done
                  if [[ -n "$internal" ]]; then
                    disable_output "$internal"
                  fi
                  layout_label="External Only"
                  ;;
                laptop)
                  kill_mirror
                  if ! is_output_enabled "$internal" "$live_json"; then
                    enable_output "$internal"
                  fi
                  if (( ''${#ext_list[@]} > 0 )); then
                    for ext in "''${ext_list[@]}"; do
                      disable_output "$ext"
                    done
                  fi
                  layout_label="Laptop Only"
                  ;;
              esac
            }

            pick_fzf() {
              local prompt="$1"
              local header="$2"
              shift 2
              printf '%s\n' "$@" |
                fzf --delimiter=$'\t' \
                  --with-nth=2 \
                  --layout=reverse \
                  --border=rounded \
                  --height=100% \
                  --prompt="$prompt" \
                  --header="$header" |
                cut -f1 || true
            }

            layout=""
            signal=""
            signal_label=""
            layout_label=""
            did_config_reload=0

            if (( $# == 0 )); then
              header="Internal: $int_display | External: ''${ext_config_name:-$ext_display}"
              if [[ -n "$ext_live_mode" ]]; then
                header="$header ($ext_live_mode''${ext_live_hdr:+, HDR: $ext_live_hdr})"
              fi
              if [[ -n "$current_profile" ]]; then
                header="$header | Saved: $current_profile"
              fi

              layout_rows=(
                $'extend\tLayout    | Extend (Laptop + External)'
                $'external\tLayout    | External Only (Desk / Gaming — keep lid open for cooling)'
                $'mirror\tLayout    | Mirror — Presentation / Projector (wl-mirror)'
                $'laptop\tLayout    | Laptop Only (Disable external output)'
              )
              layout=$(pick_fzf "Step 1/2 Layout > " "$header" "''${layout_rows[@]}")
              if [[ -z "$layout" ]]; then
                exit 0
              fi
              validate_layout "$layout"

              if [[ "$layout" != "laptop" ]]; then
                sdr_hz=$(mode_hz "$sdr_mode")
                hdr_hz=$(mode_hz "$hdr_mode")
                signal_rows=(
                  $'keep\tSignal    | Keep Current Signal (no change)'
                  $'sdr\tSignal    | SDR ('"$sdr_hz"' Hz · '"$sdr_bits"'-bit · Direct Scanout)'
                  $'hdr\tSignal    | HDR ('"$hdr_hz"' Hz · '"$hdr_bits"'-bit · Always-On HDR)'
                )
                signal=$(pick_fzf "Step 2/2 Signal > " "$header | Layout: $layout" "''${signal_rows[@]}")
                if [[ -z "$signal" ]]; then
                  exit 0
                fi
              fi
            elif (( $# == 1 )); then
              case "$1" in
                status)
                  printf 'Compositor:  Umbriel\nInternal:    %s\nExternal:    %s\nConfig name: %s\nLive mode:   %s\nLive HDR:    %s\nTargets:     sdr=%s (%s-bit) | hdr=%s (%s-bit)\nProfile:     %s\n' \
                    "$int_display" "$ext_display" "''${ext_config_name:-none}" \
                    "''${ext_live_mode:-n/a}" "''${ext_live_hdr:-n/a}" \
                    "''${sdr_mode:-n/a}" "$sdr_bits" "''${hdr_mode:-n/a}" "$hdr_bits" \
                    "''${current_profile:-none}"
                  exit 0
                  ;;
                extend|external|mirror|laptop)
                  layout="$1"
                  validate_layout "$layout"
                  ;;
                sdr|hdr|safe-1080p)
                  signal="$1"
                  ;;
                *)
                  notify_err "Unknown mode: $1"
                  usage >&2
                  exit 1
                  ;;
              esac
            elif (( $# == 2 )); then
              layout="$1"
              signal="$2"
              validate_layout "$layout"
            else
              usage >&2
              exit 1
            fi

            if [[ "$layout" == "extend" || "$layout" == "external" || "$layout" == "mirror" ]] \
              && [[ -n "$signal" && "$signal" != "keep" ]] \
              && [[ -n "$ext_primary" ]] \
              && ! is_output_enabled "$ext_primary" "$outputs_json"; then
              enable_output "$ext_primary"
              sleep 0.2
            fi
            if [[ -n "$signal" && "$signal" != "keep" ]]; then
              apply_signal "$signal"
            fi
            if (( did_config_reload )) && [[ -n "$layout" ]]; then
              sleep 0.3
            fi
            if [[ -n "$layout" ]]; then
              apply_layout "$layout"
            fi

            if [[ -n "$layout_label" && -n "$signal_label" ]]; then
              notify_ok "Display: $layout_label · $signal_label"
            elif [[ -n "$layout_label" ]]; then
              notify_ok "Display: $layout_label"
            elif [[ -n "$signal_label" ]]; then
              notify_ok "Display: $signal_label"
            fi
          '';
        };

        displayWake = pkgs.writeShellApplication {
          name = "display-wake";
          runtimeInputs = [
            pkgs.coreutils
            pkgs.gawk
          ];
          text = ''
            if [[ "''${1:-}" == "-h" || "''${1:-}" == "--help" ]]; then
              cat <<'EOF'
            Usage: display-wake

            Wake any Umbriel output stuck in Enabled: yes + Power: off after DPMS/screen-off.
            Exits 0 immediately without flicker when all enabled outputs are already powered on.
            EOF
              exit 0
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

            if (( ''${#stuck_outputs[@]} == 0 )); then
              exit 0
            fi

            for out in "''${stuck_outputs[@]}"; do
              umbriel msg output-toggle "$out" >/dev/null 2>&1 || true
              sleep 0.2
              umbriel msg output-toggle "$out" >/dev/null 2>&1 || true
              umbriel msg dpms-on "$out" >/dev/null 2>&1 || true
            done
          '';
        };

        lidHandler = pkgs.writeShellApplication {
          name = "lid-handler";
          runtimeInputs = [
            pkgs.jq
            pkgs.wlr-randr
            pkgs.coreutils
          ];
          text = ''
            usage() {
              cat <<'EOF'
            Usage: lid-handler <close|open|-h|--help>

            Clamshell-aware lid event handler for Umbriel:
              close  Disable internal display when an external output is enabled; otherwise lock & DPMS-off
              open   Re-enable and DPMS-on the internal display
            EOF
            }

            case "''${1:-}" in
              -h|--help)
                usage
                exit 0
                ;;
              close|open)
                action="$1"
                ;;
              *)
                usage >&2
                exit 1
                ;;
            esac

            flag_file="''${XDG_RUNTIME_DIR:-/tmp}/lid-disabled-internal"
            outputs_json=$(wlr-randr --json 2>/dev/null || printf '[]')
            internal=$(printf '%s\n' "$outputs_json" | jq -r '[.[] | select(.name | startswith("eDP")) | .name][0] // ""')
            ext_enabled=$(printf '%s\n' "$outputs_json" | jq -r '[.[] | select((.name | startswith("eDP") | not) and .enabled == true)] | length')
            internal_enabled=$(printf '%s\n' "$outputs_json" | jq -r --arg internal "$internal" '[.[] | select(.name == $internal and .enabled == true)] | length')
            total_enabled=$(printf '%s\n' "$outputs_json" | jq -r '[.[] | select(.enabled == true)] | length')

            case "$action" in
              close)
                if (( ext_enabled >= 1 )); then
                  if [[ -n "$internal" ]] && (( internal_enabled == 1 )); then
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
                if [[ -n "$internal" ]] && { [[ -f "$flag_file" ]] || (( total_enabled == 0 )); }; then
                  rm -f -- "$flag_file"
                  wlr-randr --output "$internal" --on || true
                  umbriel msg dpms-on "$internal" || true
                fi
                ;;
            esac
          '';
        };
      in
      {
        home = {
          packages = [
            displayMode
            displayWake
            lidHandler
            noctaliaFileSearch
            noctaliaLauncherAction
          ];

          activation = {
            initUmbrielDisplayProfile = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
              profile_file="''${XDG_CONFIG_HOME:-$HOME/.config}/umbriel/display-profile.toml"
              if [ ! -e "$profile_file" ]; then
                ${pkgs.coreutils}/bin/install -Dm644 ${defaultDisplayProfile} "$profile_file"
              fi
            '';

            initNoctaliaFileIgnore = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
              ignore_file="''${XDG_CONFIG_HOME:-$HOME/.config}/noctalia/file-ignore"
              if [ ! -e "$ignore_file" ]; then
                ${pkgs.coreutils}/bin/install -Dm644 ${defaultNoctaliaFileIgnore} "$ignore_file"
              fi
            '';
          };

          sessionVariables.TERMINAL = "wezterm";
        };

        programs.wezterm = {
          enable = true;
          enableZshIntegration = true;
        };

        programs.foot = {
          enable = true;
          server.enable = true;
          settings = {
            main = {
              font = "JetBrainsMono Nerd Font:size=12";
              pad = "10x8";
            };
            scrollback = {
              lines = 1000;
            };
            colors-dark = {
              alpha = "1.0";
              foreground = "cdd6f4";
              background = "1e1e2e";
              regular0 = "45475a";
              regular1 = "f38ba8";
              regular2 = "a6e3a1";
              regular3 = "f9e2af";
              regular4 = "89b4fa";
              regular5 = "f5c2e7";
              regular6 = "94e2d5";
              regular7 = "bac2de";
              bright0 = "585b70";
              bright1 = "f38ba8";
              bright2 = "a6e3a1";
              bright3 = "f9e2af";
              bright4 = "89b4fa";
              bright5 = "f5c2e7";
              bright6 = "94e2d5";
              bright7 = "a6adc8";
              selection-background = "585b70";
              selection-foreground = "cdd6f4";
            };
          };
        };

        xdg.configFile = {
          "umbriel/config.toml".source =
            config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/workspace/nixos/config/umbriel/config.toml";
          "noctalia/config.toml".source =
            config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/workspace/nixos/config/noctalia/config.toml";
          "wezterm/wezterm.lua".source =
            config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/workspace/nixos/config/wezterm/wezterm.lua";
        };
      };
  };
}
