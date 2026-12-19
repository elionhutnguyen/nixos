# aspects/gaming.nix
# Aspect: Gaming runtime & launchers
_: {
  den.aspects.gaming = {
    nixos =
      { pkgs, ... }:
      {
        # Expose MangoHud's Vulkan implicit layer manifests system-wide under
        # /run/current-system/sw/share/vulkan/implicit_layer.d/ for Faugus / umu-run.
        environment.systemPackages = [ pkgs.mangohud ];

        programs.gamemode = {
          enable = true;
          enableRenice = false; # Let ananicy-cpp own process/IO priorities
          settings = {
            general = {
              renice = 0;
              ioprio = "off";
              inhibit_screensaver = 1;
            };
            cpu = {
              park_cores = "no";
              pin_cores = "no";
            };
          };
        };
      };

    homeManager =
      { pkgs, ... }:
      {
        home.packages = with pkgs; [
          faugus-launcher
          gamescope
          steam-run
        ];

        programs.mangohud = {
          enable = true;
          enableSessionWide = false;
          settings = {
            no_display = true;
            toggle_hud = "Shift_R+F12";
            fps = true;
            frametime = true;
            cpu_stats = true;
            cpu_temp = true;
            gpu_stats = true;
            gpu_temp = true;
            ram = true;
            vram = true;
          };
        };
      };
  };
}
