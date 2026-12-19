# aspects/defaults.nix
# Horizontal Baseline: Repository-wide stateVersion, HM integration, Den batteries & shared laptop-base aspect
{ den, lib, ... }:
{
  den = {
    default = {
      nixos = {
        system.stateVersion = lib.mkDefault "26.05";
        home-manager = {
          backupFileExtension = "backup";
          useGlobalPkgs = true;
          useUserPackages = true;
        };
      };
      homeManager.home.stateVersion = lib.mkDefault "26.05";
      includes = [
        den.batteries.define-user
        den.batteries.hostname
        den.batteries.primary-user
        den.batteries.host-aspects
      ];
    };

    aspects.laptop-base.includes = with den.aspects; [
      system
      nix-daemon
      nvidia-prime
      power-management
      locale
      storage
      media
      gaming
      xdg
      theming
      desktop
      waydroid
      zsh
      brave
    ];

    schema.user.includes = [ den.batteries.user-aspects ];
  };
}
