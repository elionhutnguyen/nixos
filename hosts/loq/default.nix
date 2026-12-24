# hosts/loq/default.nix
# Host Entity: Lenovo LOQ 15AHP11 hardware bindings & composed system/desktop aspects
{ den, inputs, ... }:
{
  den = {
    hosts.x86_64-linux.loq = {
      users.elio = {
        classes = [
          "homeManager"
          "user"
        ];
      };
    };

    aspects.loq = {
      nixos =
        {
          config,
          lib,
          pkgs,
          ...
        }:
        let
          startUmbrielNvidia = pkgs.writeShellApplication {
            name = "start-umbriel-nvidia";
            runtimeInputs = [
              pkgs.coreutils
              pkgs.jq
              pkgs.systemd
              pkgs.wlr-randr
            ];
            text = ''
              has_ext_connected() {
                local status_file status
                for status_file in /sys/class/drm/card*-HDMI-A-*/status /sys/class/drm/card*-DP-*/status; do
                  if [[ -r "$status_file" ]]; then
                    status=""
                    read -r status < "$status_file" || true
                    if [[ "$status" == "connected" ]]; then
                      return 0
                    fi
                  fi
                done
                return 1
              }

              ext_connected=0
              if has_ext_connected; then
                ext_connected=1
              elif [[ -x /run/wrappers/bin/sudo && -x /run/current-system/sw/bin/nvidia-drm-probe ]]; then
                /run/wrappers/bin/sudo -n /run/current-system/sw/bin/nvidia-drm-probe >/dev/null 2>&1 || true
                sleep 0.3
                if has_ext_connected; then
                  ext_connected=1
                fi
              fi

              if (( ext_connected )); then
                nv="$(readlink -f /dev/dri/by-path/pci-0000:01:00.0-card)"
                amd="$(readlink -f /dev/dri/by-path/pci-0000:64:00.0-card 2>/dev/null || true)"
                if [[ -n "$amd" && -e "$amd" && "$amd" != "$nv" ]]; then
                  export WLR_DRM_DEVICES="$nv:$amd"
                else
                  export WLR_DRM_DEVICES="$nv"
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
                  for (( i = 0; i < 30; i++ )); do
                    if systemctl --user is-active --quiet umbriel.service 2>/dev/null; then
                      wd=""
                      while IFS='=' read -r k v; do
                        if [[ "$k" == "WAYLAND_DISPLAY" ]]; then
                          wd="$v"
                          break
                        fi
                      done < <(systemctl --user show-environment 2>/dev/null || true)
                      if [[ -n "$wd" ]] && WAYLAND_DISPLAY="$wd" wlr-randr --json 2>/dev/null | jq -e 'any(.[]; (.name | startswith("eDP") | not) and .enabled == true)' >/dev/null 2>&1 && WAYLAND_DISPLAY="$wd" wlr-randr --output eDP-1 --off >/dev/null 2>&1; then
                        break
                      fi
                    fi
                    sleep 0.5
                  done
                ) &
                edp_off_pid=$!
              else
                unset WLR_DRM_DEVICES
                printf 'start-umbriel-nvidia: no external HDMI/DP display connected; falling back to default Umbriel session.\n' >&2
              fi

              rc=0
              ${lib.getExe' config.programs.umbriel.package "start-umbriel"} || rc=$?
              systemctl --user unset-environment WLR_DRM_DEVICES 2>/dev/null || true
              exit "$rc"
            '';
          };
        in
        {
          imports = [
            ./_hardware-configuration.nix
            (import ./_rtl8852bd-bt.nix { inherit inputs; })
          ];

          # Lag-free external HDMI/DP session using RTX 5060 as primary DRM renderer (no BIOS change needed)
          services = {
            displayManager.sessionPackages = [
              (pkgs.writeTextFile {
                name = "umbriel-nvidia";
                destination = "/share/wayland-sessions/umbriel-nvidia.desktop";
                derivationArgs.passthru.providedSessions = [ "umbriel-nvidia" ];
                text = ''
                  [Desktop Entry]
                  Name=Umbriel (NVIDIA Primary)
                  Comment=Umbriel compositor with RTX 5060 primary renderer for external HDMI/DP
                  Exec=${lib.getExe startUmbrielNvidia}
                  Type=Application
                  DesktopNames=Umbriel
                '';
              })
            ];

            # Event-driven Fn+Q platform-profile -> power-profiles-daemon sync (no polling)
            udev.extraRules = ''
              ACTION=="change", SUBSYSTEM=="platform-profile", KERNEL=="platform-profile-0", TAG+="systemd", ENV{SYSTEMD_WANTS}="loq-power-sync.service"
            '';
          };

          systemd.services = {
            # Lenovo LOQ 15AHP11 battery conservation (~75-80% cap via modern charge_types sysfs)
            loq-battery-conservation = {
              description = "Enable Lenovo battery conservation mode (Long_Life ~80% cap)";
              wantedBy = [ "multi-user.target" ];
              after = [ "systemd-udev-settle.service" ];
              serviceConfig = {
                Type = "oneshot";
                RemainAfterExit = true;
              };
              script = ''
                if [ -w /sys/class/power_supply/BAT0/charge_types ]; then
                  echo Long_Life > /sys/class/power_supply/BAT0/charge_types
                fi
              '';
            };

            loq-power-sync = {
              description = "Sync Lenovo Fn+Q platform-profile changes with power-profiles-daemon";
              path = [ pkgs.power-profiles-daemon ];
              serviceConfig.Type = "oneshot";
              script = ''
                if [ ! -r /sys/class/platform-profile/platform-profile-0/profile ]; then
                  exit 0
                fi
                read -r p0 < /sys/class/platform-profile/platform-profile-0/profile || exit 0
                p1=""
                if [ -r /sys/class/platform-profile/platform-profile-1/profile ]; then
                  read -r p1 < /sys/class/platform-profile/platform-profile-1/profile || true
                fi

                case "$p0" in
                  low-power)
                    target_ppd="power-saver"
                    target_p1="low-power"
                    ;;
                  balanced)
                    target_ppd="balanced"
                    target_p1="balanced"
                    ;;
                  balanced-performance | performance)
                    target_ppd="performance"
                    target_p1="performance"
                    ;;
                  *)
                    exit 0
                    ;;
                esac

                cur_ppd="$(powerprofilesctl get 2>/dev/null || true)"
                if [ "$cur_ppd" != "$target_ppd" ] || [ "$p1" != "$target_p1" ]; then
                  powerprofilesctl set "$target_ppd"
                fi
              '';
            };
          };

          hardware.nvidia = {
            # Keep nvidia-powerd enabled on LOQ RTX 5060 (Blackwell): disabling it caps
            # Current Power Limit at 45 W across all modes, whereas dynamicBoost scales
            # dynamically (60 W Balanced -> up to 115 W Performance) while RTD3 D3cold
            # still suspends cleanly (the boot-time JPAC log line is harmless).
            dynamicBoost.enable = true;

            prime = {
              nvidiaBusId = "PCI:1:0:0"; # 01:00.0 (NVIDIA RTX 5060 Mobile)
              amdgpuBusId = "PCI:100:0:0"; # 64:00.0 (AMD Radeon 780M, 0x64 = 100)
            };
          };
        };

      includes = [ den.aspects.laptop-base ];
    };
  };
}
