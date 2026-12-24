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
            pkgs.evtest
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

          # Give Bluetooth keyboards stable symlinks for BongoCat (60-persistent-input.rules skips BT)
          udev.extraRules = ''
            ACTION=="add|change", SUBSYSTEM=="input", KERNEL=="event*", ENV{ID_BUS}=="bluetooth", ENV{ID_INPUT_KEYBOARD}=="1", SYMLINK+="input/by-id/bt-%k-event-kbd"
          '';
        };
      };

    user = {
      extraGroups = [
        "i2c"
        "input"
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
        defaultNoctaliaFileIgnore = pkgs.writeText "noctalia-file-ignore" ''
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
          result
          result-*
        '';

        noctaliaFileSearch = pkgs.writeShellApplication {
          name = "noctalia-file-search";
          runtimeInputs = [
            pkgs.fd
            pkgs.coreutils
          ];
          text = builtins.readFile ../scripts/noctalia-file-search.sh;
        };

        noctaliaLauncherAction = pkgs.writeShellApplication {
          name = "noctalia-launcher-action";
          runtimeInputs = [
            pkgs.python3
            pkgs.xdg-utils
            pkgs.util-linux
            pkgs.coreutils
          ];
          text = builtins.readFile ../scripts/noctalia-launcher-action.sh;
        };

        displayMode = pkgs.writeShellApplication {
          name = "display-mode";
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
          text = builtins.readFile ../scripts/display-mode.sh;
        };

        displayWake = pkgs.writeShellApplication {
          name = "display-wake";
          runtimeInputs = [
            pkgs.coreutils
            pkgs.gawk
          ];
          text = builtins.readFile ../scripts/display-wake.sh;
        };

        lidHandler = pkgs.writeShellApplication {
          name = "lid-handler";
          runtimeInputs = [
            pkgs.jq
            pkgs.wlr-randr
            pkgs.coreutils
          ];
          text = builtins.readFile ../scripts/lid-handler.sh;
        };

        bongocatWatch = pkgs.writeShellApplication {
          name = "bongocat-watch";
          runtimeInputs = [
            pkgs.coreutils
            pkgs.evtest
          ];
          text = builtins.readFile ../scripts/bongocat-watch.sh;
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

        waydroidToggle = pkgs.writeShellApplication {
          name = "waydroid-toggle";
          runtimeInputs = [
            pkgs.util-linux
            pkgs.libnotify
            pkgs.coreutils
          ];
          text = builtins.readFile ../scripts/waydroid-toggle.sh;
        };
      in
      {
        home = {
          packages = [
            bongocatWatch
            displayMode
            displayWake
            lidHandler
            noctaliaFileSearch
            noctaliaLauncherAction
            screenOcr
            waydroidToggle
          ];

          activation = {
            initNoctaliaFileIgnore = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
              ignore_file="''${XDG_CONFIG_HOME:-$HOME/.config}/noctalia/file-ignore"
              if [ ! -e "$ignore_file" ]; then
                ${pkgs.coreutils}/bin/install -Dm644 ${defaultNoctaliaFileIgnore} "$ignore_file"
              fi
            '';
          };

          sessionVariables.TERMINAL = "wezterm";
        };

        programs.wezterm = {
          enable = true;
          enableZshIntegration = true;
        };

        programs.foot = {
          enable = true;
          server.enable = true;
          settings = {
            main = {
              font = "JetBrainsMono Nerd Font:size=12";
              pad = "10x8";
              initial-color-theme = "dark";
            };
            scrollback = {
              lines = 1000;
            };
            colors-dark = {
              alpha = "1.0";
              foreground = "cdd6f4";
              background = "1e1e2e";
              regular0 = "45475a";
              regular1 = "f38ba8";
              regular2 = "a6e3a1";
              regular3 = "f9e2af";
              regular4 = "89b4fa";
              regular5 = "f5c2e7";
              regular6 = "94e2d5";
              regular7 = "bac2de";
              bright0 = "585b70";
              bright1 = "f38ba8";
              bright2 = "a6e3a1";
              bright3 = "f9e2af";
              bright4 = "89b4fa";
              bright5 = "f5c2e7";
              bright6 = "94e2d5";
              bright7 = "a6adc8";
              selection-background = "585b70";
              selection-foreground = "cdd6f4";
            };
            colors-light = {
              alpha = "1.0";
              foreground = "4c4f69";
              background = "eff1f5";
              regular0 = "5c5f77";
              regular1 = "d20f39";
              regular2 = "40a02b";
              regular3 = "df8e1d";
              regular4 = "1e66f5";
              regular5 = "ea76cb";
              regular6 = "179299";
              regular7 = "acb0be";
              bright0 = "6c6f85";
              bright1 = "d20f39";
              bright2 = "40a02b";
              bright3 = "df8e1d";
              bright4 = "1e66f5";
              bright5 = "ea76cb";
              bright6 = "179299";
              bright7 = "bcc0cc";
              selection-background = "acb0be";
              selection-foreground = "4c4f69";
            };
          };
        };

        xdg = {
          configFile = {
            "umbriel/config.toml".source =
              config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/workspace/nixos/config/umbriel/config.toml";
            "noctalia/config.toml".source =
              config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/workspace/nixos/config/noctalia/config.toml";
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
