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
            Usage: display-mode [extend|mirror|external|laptop|144-sdr|144-hdr|120-sdr|120-hdr|120-auto|status|-h|--help]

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

            apply_profile() {
              local profile_name="$1"
              local body="$2"
              local profile_dir tmp_file
              profile_dir=$(dirname "$profile_file")
              mkdir -p "$profile_dir"
              tmp_file=$(mktemp "$profile_dir/.display-profile.XXXXXX")
              {
                printf '# profile: %s\n' "$profile_name"
                printf '[output."Xiaomi Corporation Mi Monitor 5745300001023"]\n'
                printf '%s\n' "$body"
              } > "$tmp_file"
              chmod 644 "$tmp_file"
              mv -f "$tmp_file" "$profile_file"
              if ! umbriel msg config-reload >/dev/null 2>&1; then
                notify_err "Saved $profile_name, but failed to reload Umbriel config."
                exit 1
              fi
              notify_ok "Xiaomi profile: $profile_name"
            }

            if (( $# == 0 )); then
              header="Compositor: Umbriel | Internal: $int_display | External: $ext_display"
              if [[ -n "$current_profile" ]]; then
                header="$header | Profile: $current_profile"
              fi
              choice="$(
                printf '%s\n' \
                  $'extend\tExtend    (Internal + External)' \
                  $'mirror\tMirror    (Clone Internal -> External)' \
                  $'external\tExternal  (External Only, Laptop Off)' \
                  $'laptop\tLaptop    (Internal Only, External Off)' \
                  $'144-sdr\t144Hz SDR (Xiaomi 8-bit, HDR off, VRR fullscreen)' \
                  $'144-hdr\t144Hz HDR (Xiaomi HDR on, gamma22, no direct scanout)' \
                  $'120-sdr\t120Hz SDR (Xiaomi 10-bit, HDR off, no direct scanout)' \
                  $'120-hdr\t120Hz HDR (Xiaomi 10-bit, HDR on, gamma22)' \
                  $'120-auto\t120Hz Auto (Xiaomi 10-bit, HDR auto, gamma22)' |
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
                printf 'Compositor: Umbriel\nInternal:   %s\nExternal:   %s\nProfile:    %s\n' \
                  "$int_display" "$ext_display" "''${current_profile:-none}"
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
              144-sdr)
                apply_profile "144-sdr" $'mode = "2560x1440@143.981"\nbit_depth = 8\nhdr = "off"\nvrr = "fullscreen"\nscale = 1.0\ncyclic_workspaces = true'
                ;;
              144-hdr)
                apply_profile "144-hdr" $'mode = "2560x1440@143.981"\nhdr = "on"\nsdr_transfer = "gamma22"\ndirect_scanout = false\nvrr = "fullscreen"\nscale = 1.0\ncyclic_workspaces = true'
                ;;
              120-sdr)
                apply_profile "120-sdr" $'mode = "2560x1440@119.998"\nbit_depth = 10\nhdr = "off"\ndirect_scanout = false\nvrr = "fullscreen"\nscale = 1.0\ncyclic_workspaces = true'
                ;;
              120-hdr)
                apply_profile "120-hdr" $'mode = "2560x1440@119.998"\nbit_depth = 10\nhdr = "on"\nsdr_transfer = "gamma22"\ndirect_scanout = false\nvrr = "fullscreen"\nscale = 1.0\ncyclic_workspaces = true'
                ;;
              120-auto)
                apply_profile "120-auto" $'mode = "2560x1440@119.998"\nbit_depth = 10\nhdr = "auto"\nsdr_transfer = "gamma22"\ndirect_scanout = false\nvrr = "fullscreen"\nscale = 1.0\ncyclic_workspaces = true'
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
