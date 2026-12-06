# aspects/waydroid.nix
# Aspect: Waydroid Android container (nftables-compatible for kernel >= 6.17)
_: {
  den.aspects.waydroid.nixos =
    { pkgs, ... }:
    {
      virtualisation.waydroid = {
        enable = true;
        package = pkgs.waydroid-nftables;
      };
    };
}
