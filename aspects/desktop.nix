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
        };
      };

    user = {
      extraGroups = [ "i2c" ];
    };

    homeManager =
      {
        config,
        lib,
        pkgs,
        ...
      }:
      let
        defaultDisplayProfile = pkgs.writeText "display-profile.toml" ''
          # profile: 144-sdr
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
            Usage: display-mode [extend|mirror|external|laptop|safe-1080p|144-sdr|120-auto|120-hdr|180-auto|180-hdr|180-sdr|status|-h|--help]

            Interactive fzf picker opens when no argument is given.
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
            mode_180=""
            mode_144=""
            mode_120=""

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
                      best180_px = -1; best180_hz = -1; mode180 = ""
                      best144_px = -1; best144_hz = -1; mode144 = ""
                      best120_px = -1; best120_hz = -1; mode120 = ""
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
                        if (index($0, "(current)") > 0) {
                          live_mode = w "x" h " @ " hz_str " Hz"
                        }
                        if (hz >= 178 && hz <= 182 && (px > best180_px || (px == best180_px && hz > best180_hz))) {
                          best180_px = px; best180_hz = hz; mode180 = w "x" h "@" hz_str
                        }
                        if (hz >= 142 && hz <= 145 && (px > best144_px || (px == best144_px && hz > best144_hz))) {
                          best144_px = px; best144_hz = hz; mode144 = w "x" h "@" hz_str
                        }
                        if (hz >= 118 && hz <= 122 && (px > best120_px || (px == best120_px && hz > best120_hz))) {
                          best120_px = px; best120_hz = hz; mode120 = w "x" h "@" hz_str
                        }
                      }
                    }
                    END {
                      if (cfg_name == "") cfg_name = target
                      printf "%s\n%s\n%s\n%s\n%s\n%s\n", cfg_name, live_mode, live_hdr, mode180, mode144, mode120
                    }
                  '
                )
                ext_config_name="''${umbriel_info[0]:-$ext_primary}"
                ext_live_mode="''${umbriel_info[1]:-}"
                ext_live_hdr="''${umbriel_info[2]:-}"
                mode_180="''${umbriel_info[3]:-}"
                mode_144="''${umbriel_info[4]:-}"
                mode_120="''${umbriel_info[5]:-}"
              else
                ext_config_name="$ext_primary"
              fi
            fi

            kill_mirror() {
              pkill -x wl-mirror >/dev/null 2>&1 || true
            }

            enable_output() {
              wlr-randr --output "$1" --on
            }

            disable_output() {
              wlr-randr --output "$1" --off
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
              notify_ok "$ext_config_name: $profile_name ($required_mode)"
            }

            if (( $# == 0 )); then
              header="Internal: $int_display | External: ''${ext_config_name:-$ext_display}"
              if [[ -n "$ext_live_mode" ]]; then
                header="$header ($ext_live_mode''${ext_live_hdr:+, HDR: $ext_live_hdr})"
              fi
              if [[ -n "$current_profile" ]]; then
                header="$header | Saved: $current_profile"
              fi

              menu_rows=(
                $'extend\tLayout    | Extend (Laptop + External)'
                $'mirror\tLayout    | Mirror — Presentation / Projector (wl-mirror, keeps workspaces intact)'
                $'external\tLayout    | External Only (Best for Desk / Gaming — keep lid open for cooling)'
                $'laptop\tLayout    | Laptop Only (Disable external output)'
                $'safe-1080p\tProjector | Safe Compatibility (1920x1080 @ 60 Hz · 8-bit · SDR)'
              )
              if [[ -n "$mode_180" ]]; then
                menu_rows+=(
                  $'180-auto\tSignal    | 180 Hz · 10-bit · Auto HDR  (DP 1.4 — Best All-Round)'
                  $'180-hdr\tSignal    | 180 Hz · 10-bit · HDR On    (DP 1.4 — Always-On HDR)'
                  $'180-sdr\tSignal    | 180 Hz · 10-bit · SDR       (DP 1.4 — Pure SDR)'
                )
              fi
              if [[ -n "$mode_144" ]]; then
                menu_rows+=(
                  $'144-sdr\tSignal    | 144 Hz · 8-bit  · SDR       (HDMI — Smoothest Everyday & SDR Games)'
                )
              fi
              if [[ -n "$mode_120" ]]; then
                menu_rows+=(
                  $'120-auto\tSignal    | 120 Hz · 10-bit · Auto HDR  (HDMI — SDR Desktop + Auto HDR Video/Games)'
                  $'120-hdr\tSignal    | 120 Hz · 10-bit · HDR On    (HDMI — Always-On HDR, Bright Desktop)'
                )
              fi

              choice="$(
                printf '%s\n' "''${menu_rows[@]}" |
                  fzf --delimiter=$'\t' \
                    --with-nth=2 \
                    --layout=reverse \
                    --border=rounded \
                    --height=100% \
                    --prompt="Display Mode > " \
                    --header="$header" |
                  cut -f1 || true
              )"
              if [[ -z "$choice" ]]; then
                exit 0
              fi
              mode="$choice"
            else
              mode="$1"
            fi

            case "$mode" in
              status)
                printf 'Compositor:  Umbriel\nInternal:    %s\nExternal:    %s\nConfig name: %s\nLive mode:   %s\nLive HDR:    %s\nModes:       180=%s | 144=%s | 120=%s\nProfile:     %s\n' \
                  "$int_display" "$ext_display" "''${ext_config_name:-none}" \
                  "''${ext_live_mode:-n/a}" "''${ext_live_hdr:-n/a}" \
                  "''${mode_180:-n/a}" "''${mode_144:-n/a}" "''${mode_120:-n/a}" \
                  "''${current_profile:-none}"
                ;;
              extend)
                kill_mirror
                if [[ -n "$internal" ]]; then
                  enable_output "$internal"
                fi
                if (( ''${#ext_list[@]} > 0 )); then
                  for ext in "''${ext_list[@]}"; do
                    enable_output "$ext"
                  done
                fi
                notify_ok "Extend ($int_display + $ext_display)"
                ;;
              mirror)
                if (( ''${#ext_list[@]} == 0 )) || [[ -z "$internal" ]]; then
                  notify_err "Mirror requires both an internal and an external display."
                  exit 1
                fi
                kill_mirror
                enable_output "$internal"
                for ext in "''${ext_list[@]}"; do
                  enable_output "$ext"
                done
                setsid -f wl-mirror --fullscreen-output "$ext_primary" "$internal" </dev/null >/dev/null 2>&1
                notify_ok "Mirror ($internal -> $ext_primary)"
                ;;
              external)
                if (( ''${#ext_list[@]} == 0 )); then
                  notify_err "No external display detected; keeping internal screen on."
                  exit 1
                fi
                kill_mirror
                for ext in "''${ext_list[@]}"; do
                  enable_output "$ext"
                done
                if [[ -n "$internal" ]]; then
                  disable_output "$internal"
                fi
                notify_ok "External Only ($ext_display)"
                ;;
              laptop)
                if [[ -z "$internal" ]]; then
                  notify_err "No internal display detected; keeping current displays on."
                  exit 1
                fi
                kill_mirror
                enable_output "$internal"
                if (( ''${#ext_list[@]} > 0 )); then
                  for ext in "''${ext_list[@]}"; do
                    disable_output "$ext"
                  done
                fi
                notify_ok "Laptop Only ($internal)"
                ;;
              safe-1080p)
                if [[ -z "$ext_primary" ]]; then
                  notify_err "No external display detected for Safe 1080p60."
                  exit 1
                fi
                kill_mirror
                if wlr-randr --output "$ext_primary" --on --mode 1920x1080@60 >/dev/null 2>&1 ||
                  wlr-randr --output "$ext_primary" --on --mode 1920x1080 >/dev/null 2>&1; then
                  notify_ok "Projector Safe 1080p60 ($ext_primary)"
                else
                  notify_err "Failed to set 1920x1080 on $ext_primary."
                  exit 1
                fi
                ;;
              180-auto)
                apply_profile "180-auto" "$mode_180" \
                  $'mode = "'"$mode_180"$'"\nbit_depth = 10\nhdr = "auto"\nsdr_transfer = "gamma22"\nsdr_white = 350\ndirect_scanout = false\nvrr = "fullscreen"\nscale = 1.0\ncyclic_workspaces = true'
                ;;
              180-hdr)
                apply_profile "180-hdr" "$mode_180" \
                  $'mode = "'"$mode_180"$'"\nbit_depth = 10\nhdr = "on"\nsdr_transfer = "srgb"\nsdr_white = 350\ndirect_scanout = false\nvrr = "fullscreen"\nscale = 1.0\ncyclic_workspaces = true'
                ;;
              180-sdr)
                apply_profile "180-sdr" "$mode_180" \
                  $'mode = "'"$mode_180"$'"\nbit_depth = 10\nhdr = "off"\nvrr = "fullscreen"\nscale = 1.0\ncyclic_workspaces = true'
                ;;
              144-sdr)
                apply_profile "144-sdr" "$mode_144" \
                  $'mode = "'"$mode_144"$'"\nbit_depth = 8\nhdr = "off"\nvrr = "fullscreen"\nscale = 1.0\ncyclic_workspaces = true'
                ;;
              120-auto)
                apply_profile "120-auto" "$mode_120" \
                  $'mode = "'"$mode_120"$'"\nbit_depth = 10\nhdr = "auto"\nsdr_transfer = "gamma22"\nsdr_white = 350\ndirect_scanout = false\nvrr = "fullscreen"\nscale = 1.0\ncyclic_workspaces = true'
                ;;
              120-hdr)
                apply_profile "120-hdr" "$mode_120" \
                  $'mode = "'"$mode_120"$'"\nbit_depth = 10\nhdr = "on"\nsdr_transfer = "srgb"\nsdr_white = 350\ndirect_scanout = false\nvrr = "fullscreen"\nscale = 1.0\ncyclic_workspaces = true'
                ;;
              *)
                notify_err "Unknown mode: $mode"
                usage >&2
                exit 1
                ;;
            esac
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

            outputs_json=$(wlr-randr --json 2>/dev/null || printf '[]')
            internal=$(printf '%s\n' "$outputs_json" | jq -r '[.[] | select(.name | startswith("eDP")) | .name][0] // ""')
            ext_enabled=$(printf '%s\n' "$outputs_json" | jq -r '[.[] | select((.name | startswith("eDP") | not) and .enabled == true)] | length')

            case "$action" in
              close)
                if (( ext_enabled >= 1 )); then
                  if [[ -n "$internal" ]]; then
                    wlr-randr --output "$internal" --off || true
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
            lidHandler
          ];

          activation.initUmbrielDisplayProfile = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
            profile_file="''${XDG_CONFIG_HOME:-$HOME/.config}/umbriel/display-profile.toml"
            if [ ! -e "$profile_file" ]; then
              ${pkgs.coreutils}/bin/install -Dm644 ${defaultDisplayProfile} "$profile_file"
            fi
          '';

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
