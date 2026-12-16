# hosts/tuf/default.nix
# Host Entity: ASUS TUF hardware bindings & composed system/desktop aspects
{ den, ... }:
{
  den = {
    hosts.x86_64-linux.tuf = {
      users.elio = {
        classes = [
          "homeManager"
          "user"
        ];
      };
    };

    aspects.tuf = {
      nixos = {
        imports = [ ./_hardware-configuration.nix ];

        boot = {
          kernelModules = [ "asus_nb_wmi" ];
          extraModprobeConfig = ''
            options rtw88_pci disable_aspm=1
            options rtw88_core disable_lps_deep=1
          '';
        };

        networking.networkmanager.wifi.scanRandMacAddress = false; # Keep disabled for Realtek rtw88 scan stability

        services.udev.extraRules = ''
          ACTION=="add|change", SUBSYSTEM=="power_supply", ATTR{charge_control_end_threshold}!="", ATTR{charge_control_end_threshold}="80"
        '';

        hardware.nvidia.prime = {
          nvidiaBusId = "PCI:1:0:0";
          amdgpuBusId = "PCI:5:0:0";
        };
      };

      includes = with den.aspects; [
        system
        nix-daemon
        nvidia-prime
        power-management
        locale
        storage
        media
        xdg
        theming
        desktop
        waydroid
        zsh
        brave
      ];
    };
  };
}
