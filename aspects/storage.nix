# aspects/storage.nix
# Horizontal Aspect: Cross-class removable media mounting & virtual filesystems
_: {
  den.aspects.storage = {
    nixos =
      { config, lib, ... }:
      {
        services = {
          udisks2.enable = true;
          gvfs.enable = true;
        };

        programs.localsend = {
          enable = true;
          openFirewall = true;
        };

        systemd.tmpfiles.rules = lib.mkIf (config.fileSystems ? "/home/data") [
          "d /home/data 0775 root users -"
        ];
      };

    homeManager =
      { pkgs, ... }:
      {
        services.udiskie.enable = true;

        home.packages = [ pkgs.rclone ];

        xdg.configFile."rclone/bisync-filters.txt".text = ''
          - .git/**
          - .DS_Store
          - *.swp
          - *.swo
          - *~
          - *.tmp
          - .Trash-*/**
        '';
      };
  };
}
