# aspects/nvidia-prime.nix
# Aspect: NVIDIA PRIME offload, VAAPI acceleration, RTD3 power management, HDMI hotplug probe & clean shutdown unload
_: {
  den.aspects.nvidia-prime.nixos =
    { lib, pkgs, ... }:
    let
      gpuStatus = pkgs.writeShellApplication {
        name = "gpu-status";
        runtimeInputs = [ pkgs.coreutils ];
        text = builtins.readFile ../scripts/gpu-status.sh;
      };

      nvidiaDrmProbe = pkgs.writeShellApplication {
        name = "nvidia-drm-probe";
        runtimeInputs = [
          pkgs.coreutils
          pkgs.util-linux
        ];
        text = builtins.readFile ../scripts/nvidia-drm-probe.sh;
      };

      nvidiaUnload = pkgs.writeShellApplication {
        name = "nvidia-unload";
        runtimeInputs = [
          pkgs.coreutils
          pkgs.kmod
        ];
        text = builtins.readFile ../scripts/nvidia-unload.sh;
      };
    in
    {
      environment.systemPackages = [
        gpuStatus
        nvidiaDrmProbe
      ];

      security.sudo.extraRules = [
        {
          groups = [ "wheel" ];
          commands = [
            {
              command = "/run/current-system/sw/bin/nvidia-drm-probe";
              options = [ "NOPASSWD" ];
            }
          ];
        }
      ];

      services.udev.extraRules = ''
        ACTION=="change", SUBSYSTEM=="power_supply", ENV{POWER_SUPPLY_TYPE}!="Battery", ENV{POWER_SUPPLY_ONLINE}=="1", TAG+="systemd", ENV{SYSTEMD_WANTS}="nvidia-drm-probe.service"
        ACTION=="change", SUBSYSTEM=="drm", ENV{HOTPLUG}=="1", TAG+="systemd", ENV{SYSTEMD_WANTS}="nvidia-drm-probe.service"
      '';

      systemd.services = {
        nvidia-drm-probe = {
          description = "Probe NVIDIA DRM connectors after RTD3 wake";
          serviceConfig = {
            Type = "oneshot";
            ExecStart = "${lib.getExe nvidiaDrmProbe} --udev";
          };
        };

        nvidia-unload-on-shutdown = {
          description = "Unload NVIDIA kernel modules cleanly before shutdown";
          wantedBy = [ "multi-user.target" ];
          before = [
            "display-manager.service"
            "greetd.service"
            "systemd-user-sessions.service"
            "nvidia-powerd.service"
          ];
          serviceConfig = {
            Type = "oneshot";
            RemainAfterExit = true;
            ExecStart = "${pkgs.coreutils}/bin/true";
            ExecStop = "${lib.getExe nvidiaUnload}";
            TimeoutStopSec = 10;
          };
        };
      };

      hardware = {
        enableRedistributableFirmware = true;

        graphics = {
          enable = true;
          enable32Bit = true;
          extraPackages = with pkgs; [
            nvidia-vaapi-driver
          ];
        };

        nvidia = {
          modesetting.enable = true;
          powerManagement = {
            enable = true;
            finegrained = true;
          };
          open = true;

          prime.offload = {
            enable = true;
            enableOffloadCmd = true;
          };
        };
      };

      services.xserver.videoDrivers = [ "nvidia" ];
    };
}
