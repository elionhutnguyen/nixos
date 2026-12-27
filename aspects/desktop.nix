# aspects/desktop.nix
# Aspect: Umbriel + Noctalia v5 + Noctalia Greeter + WezTerm
_: {
  den.aspects.desktop = {
    nixos =
      {
        config,
        lib,
        pkgs,
        ...
      }:
      {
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
            config.services.displayManager.noctalia-greeter.package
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
            passwordlessSyncUsers = [ "elio" ];
            cursorTheme = {
              package = pkgs.bibata-cursors;
              name = "Bibata-Modern-Classic";
            };
            settings = {
              session.default = "umbriel";
              user.default = "elio";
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
        lib,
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

        displayWake = pkgs.writeShellApplication {
          name = "display-wake";
          runtimeInputs = [
            pkgs.coreutils
            pkgs.gawk
          ];
          text = builtins.readFile ../scripts/display-wake.sh;
        };

        displayMode = pkgs.writeShellApplication {
          name = "display-mode";
          runtimeInputs =
            (with pkgs; [
              jq
              gawk
              fzf
              wl-mirror
              wlr-randr
              procps
              util-linux
              libnotify
              coreutils
            ])
            ++ [ displayWake ];
          text = builtins.readFile ../scripts/display-mode.sh;
        };

        lidHandler = pkgs.writeShellApplication {
          name = "lid-handler";
          runtimeInputs = [
            pkgs.jq
            pkgs.wlr-randr
            pkgs.coreutils
            displayWake
          ];
          text = builtins.readFile ../scripts/lid-handler.sh;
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
        home = {
          packages = [
            displayMode
            displayWake
            lidHandler
            noctaliaLauncher
            screenOcr
          ];

          sessionVariables.TERMINAL = "wezterm";
        };

        services.swayidle = {
          enable = true;
          events = {
            before-sleep = "noctalia msg session lock";
            after-resume = "${lib.getExe displayWake}";
          };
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
  };
}
