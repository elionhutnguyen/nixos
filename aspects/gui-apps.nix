# aspects/gui-apps.nix
# Aspect: Desktop productivity, academic research (Sioyek/JabRef/Obsidian/Typst), messaging, office & VS Code
_: {
  den.aspects.gui-apps.homeManager =
    { pkgs, ... }:
    let
      sioyekXcb = pkgs.symlinkJoin {
        name = "sioyek-xcb-${pkgs.sioyek.version}";
        paths = [ pkgs.sioyek ];
        nativeBuildInputs = [ pkgs.makeWrapper ];
        postBuild = ''
          wrapProgram $out/bin/sioyek \
            --set QT_QPA_PLATFORM xcb
          rm -f $out/share/applications/sioyek.desktop
          cp ${pkgs.sioyek}/share/applications/sioyek.desktop $out/share/applications/sioyek.desktop
          chmod 644 $out/share/applications/sioyek.desktop
          substituteInPlace $out/share/applications/sioyek.desktop \
            --replace-fail "Exec=sioyek" "Exec=$out/bin/sioyek"
        '';
      };

      mkAppImage = import ./_mkAppImage.nix { inherit pkgs; };
      plexo = mkAppImage {
        pname = "plexo";
        version = "1.0.0";
        url = "https://github.com/anmolkapil/plexo/releases/download/v1.0.0/plexo-1.0.0-x86_64.AppImage";
        hash = "sha256-ilvSNLzKQedeNVuQSXHq8j3naEKEQTLxZDG5otMYOn8=";
        execArgs = "--ozone-platform-hint=auto";
      };
    in
    {
      home.packages = [
        pkgs.anki-bin
        pkgs.jabref
        pkgs.materialgram
        pkgs.obsidian
        pkgs.pdfarranger
        pkgs.foliate
        pkgs.typst
        plexo
      ];

      programs = {
        sioyek = {
          enable = true;
          package = sioyekXcb;
          config = {
            custom_background_color = "#1e1e2e";
            custom_text_color = "#cdd6f4";
            custom_color_mode_empty_background_color = "#181825";
          };
        };
        onlyoffice = {
          enable = true;
          settings.titlebar = "system";
        };
        vscode.enable = true;
      };
    };
}
