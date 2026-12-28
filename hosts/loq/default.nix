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
          pkgs,
          ...
        }:
        {
          imports = [
            ./_hardware-configuration.nix
            (import ./_rtl8852bd-bt.nix { inherit inputs; })
          ];

          # Event-driven Fn+Q platform-profile -> power-profiles-daemon sync (no polling)
          # Lenovo LOQ 15AHP11 battery conservation (~75-80% cap via modern charge_types sysfs)
          services.udev.extraRules = ''
            ACTION=="change", SUBSYSTEM=="platform-profile", KERNEL=="platform-profile-0", TAG+="systemd", ENV{SYSTEMD_WANTS}="loq-power-sync.service"
            ACTION=="add|change", SUBSYSTEM=="power_supply", ATTR{charge_types}!="", ATTR{charge_types}!="*[Long_Life]*", ATTR{charge_types}="Long_Life"
          '';

          systemd.services.loq-power-sync = {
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
