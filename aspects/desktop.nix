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
          systemPackages = [
            pkgs.wl-clipboard
            pkgs.wlr-randr
            pkgs.jq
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
              output.scales = "eDP-1:1";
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

    homeManager =
      {
        config,
        lib,
        pkgs,
        ...
      }:
      let
        dailyWallpaperUser = pkgs.writeShellApplication {
          name = "daily-wallpaper";
          runtimeInputs = [
            pkgs.coreutils
            pkgs.noctalia
          ];
          text = ''
            for ((i = 0; i < 15; i++)); do
              if noctalia msg wallpaper-get >/dev/null 2>&1; then
                exec noctalia msg wallpaper-random
              fi
              sleep 1
            done
            printf 'daily-wallpaper: timed out waiting for noctalia\n' >&2
            exit 1
          '';
        };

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
                notify_ok "Mirror ($internal -> ''${ext_list[0]})"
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

        systemd.user = {
          services.daily-wallpaper = {
            Unit = {
              Description = "Rotate daily wallpaper via Noctalia";
              After = [ "noctalia.service" ];
              PartOf = [ "graphical-session.target" ];
              ConditionEnvironment = "WAYLAND_DISPLAY";
            };
            Service = {
              Type = "oneshot";
              ExecStart = lib.getExe dailyWallpaperUser;
            };
          };

          timers.daily-wallpaper = {
            Unit = {
              Description = "Daily random wallpaper rotation";
            };
            Timer = {
              OnCalendar = "daily";
              Persistent = true;
            };
            Install = {
              WantedBy = [ "graphical-session.target" ];
            };
          };
        };

        xdg.configFile = {
          "umbriel/config.toml".source =
            config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/workspace/nixos/config/umbriel/config.toml";
          "noctalia/config.toml".source =
            config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/workspace/nixos/config/noctalia/config.toml";
        };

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
