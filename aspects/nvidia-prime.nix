# aspects/nvidia-prime.nix
# Aspect: NVIDIA PRIME offload, VAAPI acceleration & fine-grained RTD3 power management
_: {
  den.aspects.nvidia-prime.nixos =
    { pkgs, ... }:
    {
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
