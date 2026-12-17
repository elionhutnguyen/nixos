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
        {
          imports = [
            ./_hardware-configuration.nix
            (import ./_rtl8852bd-bt.nix { inherit inputs; })
          ];

          system.stateVersion = "26.05";

          # Lag-free external HDMI session using RTX 5060 as primary DRM renderer (no BIOS change needed)
          services.displayManager.sessionPackages = [
            (pkgs.writeTextFile {
              name = "umbriel-nvidia";
              destination = "/share/wayland-sessions/umbriel-nvidia.desktop";
              derivationArgs.passthru.providedSessions = [ "umbriel-nvidia" ];
              text = ''
                [Desktop Entry]
                Name=Umbriel (NVIDIA Primary)
                Comment=Umbriel compositor with RTX 5060 primary renderer for external HDMI
                Exec=env WLR_DRM_DEVICES=/dev/dri/by-path/pci-0000:01:00.0-card:/dev/dri/by-path/pci-0000:64:00.0-card ${lib.getExe' config.programs.umbriel.package "start-umbriel"}
                Type=Application
                DesktopNames=Umbriel
              '';
            })
          ];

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
