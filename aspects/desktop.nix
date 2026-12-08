# aspects/desktop.nix
# Aspect: Multi-class Wayland desktop stack (Niri, Hyprland, Greetd, Noctalia, Ghostty)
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
        programs.niri = {
          enable = true;
          useNautilus = false;
        };

        programs.hyprland = {
          enable = true;
          withUWSM = true;
          xwayland.enable = true;
        };

        environment = {
          systemPackages = with pkgs; [
            xwayland-satellite
            wl-clipboard
            wl-mirror
            wlr-randr
            jq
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

          greetd = {
            enable = true;
            settings = {
              default_session = {
                command = "${lib.getExe pkgs.tuigreet} --time --remember --remember-user-session --asterisks --sessions ${config.services.displayManager.sessionData.desktops}/share/wayland-sessions --cmd ${lib.getExe' config.programs.niri.package "niri-session"}";
                user = "greeter";
              };
            };
          };
        };

        systemd.services.greetd.serviceConfig = {
          Type = "idle";
          StandardInput = "tty";
          StandardOutput = "tty";
          StandardError = "journal";
          TTYReset = true;
          TTYVHangup = true;
          TTYVTDisallocate = true;
        };
      };

    homeManager =
      { config, pkgs, ... }:
      let
        displayMode = pkgs.writeShellApplication {
          name = "display-mode";
          runtimeInputs = with pkgs; [
            jq
            fzf
            wl-mirror
            procps
            util-linux
            libnotify
            coreutils
          ];
          text = ''
            usage() {
              cat <<'EOF'
            Usage: display-mode [extend|mirror|external|laptop|status|-h|--help]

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

            if [[ -n "''${NIRI_SOCKET:-}" ]]; then
              compositor="niri"
            elif [[ -n "''${HYPRLAND_INSTANCE_SIGNATURE:-}" ]]; then
              compositor="hyprland"
            else
              notify_err "No supported Wayland compositor detected (NIRI_SOCKET or HYPRLAND_INSTANCE_SIGNATURE unset)."
              exit 1
            fi

            if [[ "$compositor" == "niri" ]]; then
              mapfile -t all_outputs < <(niri msg --json outputs | jq -r 'keys[]')
            else
              mapfile -t all_outputs < <(hyprctl monitors all -j | jq -r '.[].name')
            fi

            internal=""
            ext_list=()
            for out in "''${all_outputs[@]}"; do
              case "$out" in
                eDP*) internal="$out" ;;
                *) ext_list+=("$out") ;;
              esac
            done

            int_display="''${internal:-none}"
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

            kill_mirror() {
              pkill -x wl-mirror >/dev/null 2>&1 || true
            }

            enable_output() {
              local name="$1"
              if [[ "$compositor" == "niri" ]]; then
                niri msg output "$name" on
              else
                hyprctl eval "hl.monitor({ output = \"$name\", mode = \"preferred\", position = \"auto\", scale = 1, disabled = false, mirror = \"\" })" >/dev/null
              fi
            }

            disable_output() {
              local name="$1"
              if [[ "$compositor" == "niri" ]]; then
                niri msg output "$name" off
              else
                hyprctl eval "hl.monitor({ output = \"$name\", disabled = true })" >/dev/null
              fi
            }

            mirror_output_hypr() {
              local ext="$1"
              local src="$2"
              hyprctl eval "hl.monitor({ output = \"$ext\", mode = \"preferred\", position = \"auto\", scale = 1, disabled = false, mirror = \"$src\" })" >/dev/null
            }

            if (( $# == 0 )); then
              choice="$(
                printf '%s\n' \
                  $'extend\tExtend    (Internal + External)' \
                  $'mirror\tMirror    (Clone Internal -> External)' \
                  $'external\tExternal  (External Only, Laptop Off)' \
                  $'laptop\tLaptop    (Internal Only, External Off)' |
                  fzf --delimiter=$'\t' \
                    --with-nth=2 \
                    --layout=reverse \
                    --border=rounded \
                    --height=100% \
                    --prompt="Display Mode > " \
                    --header="Compositor: $compositor | Internal: $int_display | External: $ext_display" |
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
                printf 'Compositor: %s\nInternal:   %s\nExternal:   %s\n' "$compositor" "$int_display" "$ext_display"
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
                if [[ "$compositor" == "niri" ]]; then
                  enable_output "$internal"
                  for ext in "''${ext_list[@]}"; do
                    enable_output "$ext"
                  done
                  setsid -f wl-mirror --fullscreen-output "''${ext_list[0]}" "$internal" </dev/null >/dev/null 2>&1
                else
                  enable_output "$internal"
                  for ext in "''${ext_list[@]}"; do
                    mirror_output_hypr "$ext" "$internal"
                  done
                fi
                notify_ok "Mirror ($internal -> $ext_display)"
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
              *)
                notify_err "Unknown mode: $mode"
                usage >&2
                exit 1
                ;;
            esac
          '';
        };
      in
      {
        home.packages =
          with pkgs;
          [
            grim
            satty
          ]
          ++ [ displayMode ];

        xdg.configFile = {
          "niri".source =
            config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/workspace/nixos/config/niri";
          "hypr".source =
            config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/workspace/nixos/config/hypr";
        };

        programs = {
          ghostty = {
            enable = true;
            installVimSyntax = true;
            settings = {
              window-decoration = false;
              confirm-close-surface = false;
              mouse-hide-while-typing = true;
              clipboard-trim-trailing-spaces = true;
            };
          };

          noctalia = {
            enable = true;
            systemd.enable = true;
            checkConfig = true;
            settings = {
              shell = {
                polkit_agent = true;
                setup_wizard_enabled = false;
                telemetry_enabled = false;
                launch_apps_as_systemd_services = true;
                clipboard_image_action_command = "satty -f - --copy-command wl-copy";
              };
              bar.default = {
                position = "top";
                auto_hide = true;
                auto_hide_delay_ms = 250;
                show_on_workspace_switch = true;
                reserve_space = false;
                thickness = 28;
                margin_ends = 0;
                radius = 0;
                concave_edge_corners = false;
                padding = 10;
                widget_spacing = 4;
              };
              idle = {
                behavior_order = [
                  "lock"
                  "screen-off"
                ];
                behavior = {
                  lock = {
                    enabled = true;
                    timeout = 300;
                    action = "lock";
                  };
                  screen-off = {
                    enabled = true;
                    timeout = 600;
                    action = "screen_off";
                  };
                };
              };
            };
          };
        };
      };
  };
}
