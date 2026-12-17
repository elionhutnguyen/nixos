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
        home.packages = [
          displayMode
          lidHandler
        ];

        home.sessionVariables.TERMINAL = "wezterm";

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
