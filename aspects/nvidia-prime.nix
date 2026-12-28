# aspects/nvidia-prime.nix
# Aspect: NVIDIA PRIME offload, VAAPI acceleration, RTD3 power management, HDMI hotplug probe & clean shutdown unload
_: {
  den.aspects.nvidia-prime.nixos =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      gpuCtl = pkgs.writeShellApplication {
        name = "gpu-ctl";
        runtimeInputs = [
          pkgs.coreutils
          pkgs.util-linux
          pkgs.kmod
        ];
        text = builtins.readFile ../scripts/gpu-ctl.sh;
      };

      startUmbrielNvidia = pkgs.writeShellApplication {
        name = "start-umbriel-nvidia";
        runtimeInputs = [
          pkgs.coreutils
          pkgs.jq
          pkgs.systemd
          pkgs.wlr-randr
        ];
        runtimeEnv.START_UMBRIEL_BIN = lib.getExe' config.programs.umbriel.package "start-umbriel";
        text = builtins.readFile ../scripts/start-umbriel-nvidia.sh;
      };
    in
    {
      boot.initrd.kernelModules = [ "amdgpu" ];

      environment.systemPackages = [ gpuCtl ];

      security.sudo.extraRules = [
        {
          groups = [ "wheel" ];
          commands = [
            {
              command = "/run/current-system/sw/bin/gpu-ctl probe";
              options = [ "NOPASSWD" ];
            }
          ];
        }
      ];

      services = {
        displayManager.sessionPackages = lib.mkIf config.programs.umbriel.enable [
          (pkgs.writeTextFile {
            name = "umbriel-nvidia";
            destination = "/share/wayland-sessions/umbriel-nvidia.desktop";
            derivationArgs.passthru.providedSessions = [ "umbriel-nvidia" ];
            text = ''
              [Desktop Entry]
              Name=Umbriel (NVIDIA Primary)
              Comment=Umbriel compositor with NVIDIA dGPU primary renderer for external HDMI/DP
              Exec=${lib.getExe startUmbrielNvidia}
              Type=Application
              DesktopNames=Umbriel
            '';
          })
        ];

        udev.extraRules = ''
          ACTION=="change", SUBSYSTEM=="power_supply", ENV{POWER_SUPPLY_TYPE}!="Battery", ENV{POWER_SUPPLY_ONLINE}=="1", TAG+="systemd", ENV{SYSTEMD_WANTS}="nvidia-drm-probe.service"
          ACTION=="change", SUBSYSTEM=="drm", ENV{HOTPLUG}=="1", TAG+="systemd", ENV{SYSTEMD_WANTS}="nvidia-drm-probe.service"
        '';
      };

      systemd.services = {
        nvidia-drm-probe = {
          description = "Probe NVIDIA DRM connectors after RTD3 wake";
          serviceConfig = {
            Type = "oneshot";
            ExecStart = "${lib.getExe gpuCtl} probe --udev";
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
            ExecStop = "${lib.getExe gpuCtl} unload";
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
