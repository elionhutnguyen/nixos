# aspects/gaming.nix
# Aspect: Gaming runtime & launchers
_: {
  den.aspects.gaming.homeManager =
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
}
