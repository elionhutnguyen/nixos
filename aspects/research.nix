# aspects/research.nix
# Aspect: Academic PDF reader, reference manager & scientific typesetting
_: {
  den.aspects.research.homeManager =
    { pkgs, ... }:
    {
      programs.sioyek = {
        enable = true;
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
