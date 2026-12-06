# aspects/theming.nix
# Aspect: Cross-cutting typography & Catppuccin palette across system and user applications
_:
let
  monoFont = "JetBrainsMono Nerd Font";
  fontSize = 12;
in
{
  den.aspects.theming = {
    nixos =
      { pkgs, ... }:
      {
        fonts = {
          enableDefaultPackages = true;
          packages = with pkgs; [
            inter
            noto-fonts
            noto-fonts-cjk-sans
            noto-fonts-cjk-serif
            nerd-fonts.jetbrains-mono
          ];
          fontconfig.defaultFonts = {
            serif = [
              "Noto Serif"
              "Noto Serif CJK TC"
              "Noto Serif CJK SC"
            ];
            sansSerif = [
              "Inter"
              "Noto Sans"
              "Noto Sans CJK TC"
              "Noto Sans CJK SC"
            ];
            monospace = [ monoFont ];
            emoji = [ "Noto Color Emoji" ];
          };
        };
      };

    homeManager =
      { pkgs, ... }:
      {
        programs = {
          noctalia.settings = {
            shell.font_family = "Inter";
            theme = {
              mode = "auto";
              source = "builtin";
              builtin = "Catppuccin";
              sync_color_scheme = true;
            };
          };

          btop.settings.color_theme = "TTY";

          ghostty.settings = {
            font-family = monoFont;
            font-size = fontSize;
            theme = "light:Catppuccin Latte,dark:Catppuccin Mocha";
            background-opacity = 0.90;
            window-padding-x = 10;
            window-padding-y = 8;
            window-padding-balance = true;
            window-padding-color = "extend";
            adjust-cell-height = "10%";
          };

          delta.options.syntax-theme = "ansi";

          bat.config.theme = "ansi";

          antigravity-cli.settings.colorScheme = "terminal";
        };

        gtk = {
          enable = true;
          theme = {
            name = "adw-gtk3";
            package = pkgs.adw-gtk3;
          };
          iconTheme = {
            name = "MoreWaita";
            package = pkgs.morewaita-icon-theme;
          };
          gtk4.theme = null;
        };

        qt = {
          enable = true;
          platformTheme.name = "gtk3";
        };

        home.pointerCursor = {
          enable = true;
          package = pkgs.bibata-cursors;
          name = "Bibata-Modern-Classic";
          size = 24;
          gtk.enable = true;
          x11.enable = true;
          hyprcursor.enable = true;
        };
      };
  };
}
