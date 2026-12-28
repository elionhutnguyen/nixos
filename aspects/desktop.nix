# aspects/desktop.nix
# Aspect: Umbriel + Noctalia v5 + Noctalia Greeter + WezTerm + Typography/GTK/Qt/Cursor theming
{ lib, ... }:
{
  den.aspects.desktop = {
    nixos =
      {
        config,
        lib,
        pkgs,
        ...
      }:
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
          fontconfig = {
            subpixel.rgba = "rgb";
            defaultFonts = {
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
              monospace = [ "JetBrainsMono Nerd Font" ];
              emoji = [ "Noto Color Emoji" ];
            };
          };
        };

        programs = {
          dconf.enable = true;
          umbriel.enable = true;
          noctalia = {
            enable = true;
            systemd.enable = true;
          };
        };

        hardware.i2c.enable = true;

        environment = {
          systemPackages = [
            pkgs.wl-clipboard
            pkgs.wlr-randr
            pkgs.jq
            pkgs.ddcutil
          ];
          sessionVariables = {
            NIXOS_OZONE_WL = "1";
          };
        };

        security.pam.services.greetd.enableGnomeKeyring = true;

        services = {
          gnome = {
            gnome-keyring.enable = true;
            gcr-ssh-agent.enable = false;
          };

          displayManager.noctalia-greeter = {
            enable = true;
            cursorTheme = {
              package = pkgs.bibata-cursors;
              name = "Bibata-Modern-Classic";
            };
            settings = {
              session.default = "umbriel";
              appearance = {
                scheme = "Catppuccin";
                theme_mode = "dark";
                font_family = "Inter";
              };
              cursor.size = 24;
              keyboard.layout = "us";
              pointer = {
                accel_profile = "flat";
                accel_speed = 0.0;
              };
            };
          };

          # Workaround for NixOS/nixpkgs#582861: export session desktops XDG_DATA_DIRS to greetd
          greetd.settings.default_session.command = lib.mkForce (
            "env XDG_DATA_DIRS=${config.services.displayManager.sessionData.desktops}/share "
            + "${lib.getExe' config.services.displayManager.noctalia-greeter.package "noctalia-greeter-session"} "
            + "${lib.escapeShellArgs config.services.displayManager.noctalia-greeter.extraArgs}"
          );
        };
      };

    user = {
      extraGroups = [
        "i2c"
      ];
    };

    homeManager =
      {
        config,
        pkgs,
        ...
      }:
      let
        noctaliaLauncher = pkgs.writeShellApplication {
          name = "noctalia-launcher";
          runtimeInputs = [
            pkgs.fd
            pkgs.jq
            pkgs.xdg-utils
            pkgs.util-linux
            pkgs.coreutils
          ];
          text = builtins.readFile ../scripts/noctalia-launcher.sh;
        };

        displayCtl = pkgs.writeShellApplication {
          name = "display-ctl";
          runtimeInputs = with pkgs; [
            jq
            gawk
            fzf
            wl-mirror
            wlr-randr
            procps
            util-linux
            libnotify
            coreutils
          ];
          text = builtins.readFile ../scripts/display-ctl.sh;
        };

        screenOcr = pkgs.writeShellApplication {
          name = "screen-ocr";
          runtimeInputs = [
            pkgs.grim
            pkgs.slurp
            pkgs.wl-clipboard
            pkgs.libnotify
            pkgs.coreutils
            (pkgs.tesseract.override {
              enableLanguages = [
                "eng"
                "chi_tra"
                "vie"
              ];
            })
          ];
          text = builtins.readFile ../scripts/screen-ocr.sh;
        };
      in
      {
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

        home = {
          packages = [
            displayCtl
            noctaliaLauncher
            screenOcr
          ];

          pointerCursor = {
            enable = true;
            package = pkgs.bibata-cursors;
            name = "Bibata-Modern-Classic";
            size = 24;
            gtk.enable = true;
            x11.enable = true;
          };

          sessionVariables.TERMINAL = "wezterm";
        };

        programs.wezterm = {
          enable = true;
          enableZshIntegration = true;
        };

        xdg = {
          configFile = {
            "umbriel/config.toml".source =
              config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/workspace/nixos/config/umbriel/config.toml";
            "noctalia/config.toml".source =
              config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/workspace/nixos/config/noctalia/config.toml";
            "noctalia/file-ignore" = {
              force = true;
              text = ''
                .git/
                node_modules/
                .cache/
                .local/share/Trash/
                .local/share/Steam/
                .local/share/waydroid/
                .local/state/
                .cargo/
                .npm/
                .venv/
                __pycache__/
                .mozilla/
                .config/BraveSoftware/
                .nix-defexpr/
                games/
                result
                result-*
              '';
            };
            "wezterm/wezterm.lua".source =
              config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/workspace/nixos/config/wezterm/wezterm.lua";
          };
          desktopEntries.waydroid-stop = {
            name = "Waydroid Stop";
            exec = "waydroid session stop";
            terminal = false;
          };
        };
      };

    includes = [
      (
        { host, ... }:
        let
          userNames = builtins.attrNames host.users;
          primaryUser = builtins.head userNames;
        in
        lib.optionalAttrs (userNames != [ ]) {
          nixos.services.displayManager.noctalia-greeter = {
            passwordlessSyncUsers = userNames;
            settings.user.default = primaryUser;
          };
        }
      )
    ];
  };
}
