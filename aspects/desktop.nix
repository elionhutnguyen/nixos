# aspects/desktop.nix
# Aspect: MangoWM + Dux Shell (DMS, dux-greeter, dux-search) + Ghostty + mpvpaper + grim/slurp/satty
_: {
  den.aspects.desktop = {
    nixos =
      { pkgs, ... }:
      {
        programs = {
          dconf.enable = true;
          mango.enable = true;
          dux-shell = {
            enable = true;
            systemd.enable = true;
          };
          dux-search.enable = true;
        };

        environment = {
          systemPackages = with pkgs; [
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

          displayManager.dux-greeter = {
            enable = true;
            compositor = {
              name = "mangowc";
              customConfig = ''
                mouse_accel_profile=1
                mouse_accel_speed=0.0
                trackpad_natural_scrolling=1
                tap_to_click=1
              '';
            };
            configHome = "/home/elio";
          };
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
            wlr-randr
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

            if [[ -z "''${WAYLAND_DISPLAY:-}" ]]; then
              notify_err "No Wayland display detected (WAYLAND_DISPLAY unset)."
              exit 1
            fi

            mapfile -t all_outputs < <(wlr-randr --json | jq -r '.[].name')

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
              wlr-randr --output "$1" --on
            }

            disable_output() {
              wlr-randr --output "$1" --off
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
                    --header="Compositor: MangoWM | Internal: $int_display | External: $ext_display" |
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
                printf 'Compositor: MangoWM\nInternal:   %s\nExternal:   %s\n' "$int_display" "$ext_display"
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
                setsid -f wl-mirror --fullscreen-output "''${ext_list[0]}" "$internal" </dev/null >/dev/null 2>&1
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
            slurp
            satty
            mpvpaper
          ]
          ++ [ displayMode ];

        xdg.configFile."mango/config.conf".source =
          config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/workspace/nixos/config/mango/config.conf";

        programs.ghostty = {
          enable = true;
          installVimSyntax = true;
          settings = {
            window-decoration = false;
            confirm-close-surface = false;
            mouse-hide-while-typing = true;
            clipboard-trim-trailing-spaces = true;
          };
        };
      };
  };
}
