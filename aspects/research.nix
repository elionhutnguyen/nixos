# aspects/research.nix
# Aspect: Academic PDF reader, reference manager & scientific typesetting
_: {
  den.aspects.research.homeManager =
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
    in
    {
      programs.sioyek = {
        enable = true;
        package = sioyekXcb;
        config = {
          custom_background_color = "#1e1e2e";
          custom_text_color = "#cdd6f4";
          custom_color_mode_empty_background_color = "#181825";
        };
      };

      home.packages = with pkgs; [
        jabref
        obsidian
        typst
      ];
    };
}
