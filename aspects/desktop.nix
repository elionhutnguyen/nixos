# aspects/desktop.nix
# Aspect: Umbriel + Noctalia v5 + Noctalia Greeter + Ghostty
_: {
  den.aspects.desktop = {
    nixos =
      {
        config,
        lib,
        pkgs,
        ...
      }:
      let
        dailyWallpaper = pkgs.writeShellApplication {
          name = "daily-wallpaper";
          runtimeInputs = with pkgs; [
            coreutils
            fd
            imagemagick
            util-linux
          ];
          text = ''
            wallpaper_dir="/home/elio/pictures/wallpapers"
            user_dst="/home/elio/pictures/wallpaper-still.png"
            greeter_dst="/var/lib/noctalia-greeter/wallpaper.png"
            W=1920
            H=1080

            if [[ ! -d "$wallpaper_dir" ]]; then
              exit 0
            fi

            picked="$(
              fd --type f --ignore-case \
                --extension png --extension jpg --extension jpeg --extension webp --extension jxl \
                . "$wallpaper_dir" | shuf -n 1 || true
            )"

            if [[ -z "$picked" ]]; then
              exit 0
            fi

            tmp_png="$(mktemp --suffix=.png)"
            cleanup() {
              rm -f "$tmp_png"
            }
            trap cleanup EXIT

            magick "$picked" \
              \( +clone -resize "''${W}x''${H}^" -gravity center -extent "''${W}x''${H}" -blur 0x24 -fill "#1e1e2e" -colorize 35% \) \
              \( -clone 0 -resize "''${W}x''${H}>" \) \
              -delete 0 -gravity center -composite \
              "$tmp_png"

            install -D -m 644 -o elio -g users "$tmp_png" "$user_dst"
            install -D -m 644 -o root -g root "$tmp_png" "$greeter_dst"

            elio_uid="$(id -u elio)"
            runtime_dir="/run/user/$elio_uid"
            if [[ -d "$runtime_dir" ]]; then
              runuser -u elio -- env XDG_RUNTIME_DIR="$runtime_dir" \
                ${lib.getExe config.programs.noctalia.package} msg wallpaper-set "$user_dst" >/dev/null 2>&1 || true
            fi
          '';
        };
      in
      {
        programs = {
          dconf.enable = true;
          umbriel.enable = true;
          noctalia = {
            enable = true;
            systemd.enable = true;
          };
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

          displayManager.noctalia-greeter = {
            enable = true;
            cursorTheme = {
              package = pkgs.bibata-cursors;
              name = "Bibata-Modern-Classic";
            };
            settings = {
              session.default = "umbriel";
              user.default = "elio";
              output.scales = "eDP-1:1";
              appearance = {
                scheme = "Catppuccin";
                theme_mode = "dark";
                font_family = "Inter";
                wallpaper = {
                  path = "/var/lib/noctalia-greeter/wallpaper.png";
                  fill_mode = "crop";
                };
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

        systemd = {
          services.daily-wallpaper = {
            description = "Rotate daily wallpaper for desktop, lock screen, and greeter";
            serviceConfig = {
              Type = "oneshot";
              ExecStart = lib.getExe dailyWallpaper;
            };
          };

          timers.daily-wallpaper = {
            description = "Daily random wallpaper rotation";
            wantedBy = [ "timers.target" ];
            timerConfig = {
              OnCalendar = "daily";
              Persistent = true;
            };
          };
        };
      };

    homeManager =
      {
        config,
        pkgs,
        ...
      }:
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
                    --header="Compositor: Umbriel | Internal: $int_display | External: $ext_display" |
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
                printf 'Compositor: Umbriel\nInternal:   %s\nExternal:   %s\n' "$int_display" "$ext_display"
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
        home.packages = [
          displayMode
        ];

        xdg.configFile = {
          "umbriel/config.toml".source =
            config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/workspace/nixos/config/umbriel/config.toml";
          "noctalia/config.toml".source =
            config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/workspace/nixos/config/noctalia/config.toml";
        };
        xdg.dataFile."noctalia/plugins/gpu-status".source =
          config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/workspace/nixos/config/noctalia/plugins/gpu-status";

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
