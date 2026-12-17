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
      nixos = {
        imports = [
          ./_hardware-configuration.nix
          (import ./_rtl8852bd-bt.nix { inherit inputs; })
        ];

        system.stateVersion = "26.05";

        # Lenovo LOQ 15AHP11 battery conservation (~75-80% cap via modern charge_types sysfs)
        systemd.services.loq-battery-conservation = {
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

        hardware.nvidia.prime = {
          nvidiaBusId = "PCI:1:0:0"; # 01:00.0 (NVIDIA RTX 5060 Mobile)
          amdgpuBusId = "PCI:100:0:0"; # 64:00.0 (AMD Radeon 780M, 0x64 = 100)
        };
      };

      includes = [ den.aspects.laptop-base ];
    };
  };
}
