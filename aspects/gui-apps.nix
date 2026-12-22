# aspects/gui-apps.nix
# Aspect: Desktop productivity, browser, messaging, office & VSCode applications
_: {
  den.aspects.gui-apps.homeManager =
    { pkgs, ... }:
    let
      pname = "plexo";
      version = "1.0.0";
      src = pkgs.fetchurl {
        url = "https://github.com/anmolkapil/plexo/releases/download/v${version}/plexo-${version}-x86_64.AppImage";
        hash = "sha256-ilvSNLzKQedeNVuQSXHq8j3naEKEQTLxZDG5otMYOn8=";
      };
      appimageContents = pkgs.appimageTools.extract {
        inherit pname version src;
      };
      plexo = pkgs.appimageTools.wrapType2 {
        inherit pname version src;
        extraInstallCommands = ''
          install -dm755 "$out/share/applications" "$out/share/icons"
          desktop_file=$(find "${appimageContents}" -maxdepth 1 -name '*.desktop' | head -n 1)
          if [ -n "$desktop_file" ]; then
            install -m644 "$desktop_file" "$out/share/applications/plexo.desktop"
            sed -i 's|^Exec=.*|Exec=plexo --ozone-platform-hint=auto %U|' "$out/share/applications/plexo.desktop"
          fi
          if [ -d "${appimageContents}/usr/share/icons" ]; then
            cp -r "${appimageContents}/usr/share/icons/." "$out/share/icons/"
          else
            icon_file=$(find "${appimageContents}" -maxdepth 1 \( -name '*.png' -o -name '*.svg' \) | head -n 1)
            if [ -n "$icon_file" ]; then
              install -Dm644 "$icon_file" "$out/share/icons/hicolor/512x512/apps/plexo.''${icon_file##*.}"
            fi
          fi
        '';
      };
    in
    {
      home.packages = [
        pkgs.anki-bin
        pkgs.materialgram
        plexo
      ];

      programs = {
        onlyoffice = {
          enable = true;
          settings.titlebar = "system";
        };
        vscode.enable = true;
      };
    };
}
