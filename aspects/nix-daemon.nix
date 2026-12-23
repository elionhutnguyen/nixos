# aspects/nix-daemon.nix
# Aspect: Nix daemon, NH helper, store optimisation, GC & nix-ld
{ inputs, ... }:
{
  den.aspects.nix-daemon.nixos =
    { pkgs, ... }:
    {
      nixpkgs.config.allowUnfree = true;

      programs = {
        command-not-found.enable = false;

        nix-ld = {
          enable = true;
          libraries = with pkgs; [
            stdenv.cc.cc
            zlib
            zstd
            glib
            libGL
            openssl
          ];
        };

        nh = {
          enable = true;
          flake = "/home/elio/workspace/nixos";
          clean = {
            enable = true;
            dates = "weekly";
            extraArgs = "--keep-since 7d --keep 5";
          };
        };
      };

      nix = {
        package = pkgs.nixVersions.stable;
        channel.enable = false;
        registry.nixpkgs.flake = inputs.nixpkgs;

        settings = {
          experimental-features = [
            "nix-command"
            "flakes"
          ];
          use-xdg-base-directories = true;
          trusted-users = [ "root" ];
          min-free = 5368709120; # 5 GiB
          max-free = 16106127360; # 15 GiB
          extra-substituters = [ "https://cache.nixos-cuda.org" ];
          extra-trusted-public-keys = [
            "cache.nixos-cuda.org:74DUi4Ye579gUqzH4ziL9IyiJBlDpMRn9MBN8oNan9M="
          ];
        };

        optimise = {
          automatic = true;
          dates = "weekly";
        };
      };
    };
}
