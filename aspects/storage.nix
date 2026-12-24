# aspects/storage.nix
# Horizontal Aspect: Cross-class removable media mounting, virtual filesystems, Blip & Syncthing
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
          syncthing = {
            enable = true;
            user = "elio";
            group = "users";
            dataDir = "/home/elio/documents";
            configDir = "/home/elio/.config/syncthing";
            openDefaultPorts = true;
          };
        };

        programs.blip.enable = true;

        environment.etc."xdg/autostart/net.blip.Blip.desktop".enable = lib.mkForce false;

        fileSystems."/".options = [ "noatime" ];

        systemd.tmpfiles.rules = lib.mkIf (config.fileSystems ? "/home/data") [
          "d /home/data 0775 root users -"
        ];
      };

    homeManager =
      { pkgs, ... }:
      {
        home.packages = with pkgs; [
          rclone
          restic
        ];
      };
  };
}
