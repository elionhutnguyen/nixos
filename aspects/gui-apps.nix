# aspects/gui-apps.nix
# Aspect: Desktop productivity, browser, messaging, office & VSCode applications
_: {
  den.aspects.gui-apps.homeManager =
    { pkgs, ... }:
    {
      home.packages = [
        pkgs.anki-bin
        pkgs.materialgram
        pkgs.rayburst
      ];

      programs = {
        onlyoffice.enable = true;
        vscode.enable = true;
      };
    };
}
