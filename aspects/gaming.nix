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
    };
}
