# aspects/storage.nix
# Horizontal Aspect: Cross-class removable media mounting & virtual filesystems
{ inputs, ... }:
{
  den.aspects.storage = {
    nixos =
      { config, lib, ... }:
      {
        imports = [ inputs.blip.nixosModules.default ];

        services = {
          udisks2.enable = true;
          gvfs.enable = true;
        };

        programs.blip.enable = true;

        environment.etc."xdg/autostart/net.blip.Blip.desktop".enable = lib.mkForce false;

        systemd.tmpfiles.rules = lib.mkIf (config.fileSystems ? "/home/data") [
          "d /home/data 0775 root users -"
        ];
      };

    homeManager =
      { pkgs, ... }:
      {
        services.udiskie.enable = true;

        home.packages = with pkgs; [
          rclone
        ];
      };
  };
}
