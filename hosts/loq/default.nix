# hosts/loq/default.nix
# Host Entity: Lenovo LOQ 15AHP11 hardware bindings & composed system/desktop aspects
{ den, ... }:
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
        imports = [ ./_hardware-configuration.nix ];

        system.stateVersion = "26.05";

        # Lenovo LOQ 15AHP11 battery conservation (~75-80% cap via modern charge_types sysfs)
        services.udev.extraRules = ''
          ACTION=="add", SUBSYSTEM=="power_supply", KERNEL=="BAT0", ATTR{charge_types}="Long_Life"
        '';

        hardware.nvidia = {
          dynamicBoost.enable = true; # Unlock full RTX 5060 TGP (verify RTD3 D3cold on first boot)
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
