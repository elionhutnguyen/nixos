# aspects/gaming.nix
# Aspect: Gaming runtime & launchers
_: {
  den.aspects.gaming = {
    nixos =
      { pkgs, ... }:
      {
        # Expose MangoHud's Vulkan implicit layer manifests system-wide under
        # /run/current-system/sw/share/vulkan/implicit_layer.d/ for Faugus / umu-run.
        environment.systemPackages = [ pkgs.mangohud ];

        programs.gamemode = {
          enable = true;
          enableRenice = false; # Let ananicy-cpp own process/IO priorities
          settings = {
            general = {
              renice = 0;
              ioprio = "off";
              inhibit_screensaver = 1;
            };
            cpu = {
              park_cores = "no";
              pin_cores = "no";
            };
          };
        };
      };

    user = {
      extraGroups = [ "gamemode" ];
    };

    homeManager =
      { config, pkgs, ... }:
      let
        mkAppImage = import ./_mkAppImage.nix { inherit pkgs; };
        leshade = mkAppImage {
          pname = "leshade";
          version = "2.5.0";
          url = "https://github.com/Ishidawg/LeShade/releases/download/2.5.0/LeShade-x86_64.AppImage";
          hash = "sha256-TwZAmBO/rgOkXD52Em3qwvt/mrgKleja3NlsW+QJFdk=";
          extraPkgs = p: [ p.wineWow64Packages.minimal ];
        };
        amethyst = mkAppImage {
          pname = "amethyst-mod-manager";
          version = "2.6.6";
          url = "https://github.com/ChrisDKN/Amethyst-Mod-Manager/releases/download/v2.6.6/AmethystModManager-2.6.6-x86_64.AppImage";
          hash = "sha256-Z/f6IJELULL50SBGKmTkSpMRo/khxSZqGN7lU7PIoDk=";
          dwarfs = true;
        };
      in
      {
        home.sessionVariables.WINEPREFIX = "${config.home.homeDirectory}/games/prefixes/default";

        systemd.user.tmpfiles.rules = [
          "d %h/games 0755 - - -"
          "d %h/games/prefixes 0755 - - -"
          "d %h/games/saves 0755 - - -"
          "d %h/games/mods 0755 - - -"
        ];

        home.packages =
          with pkgs;
          [
            faugus-launcher
            gamescope
            ludusavi
            steam-run
            winetricks
          ]
          ++ [
            leshade
            amethyst
          ];

        xdg = {
          desktopEntries.amethyst-nxm = {
            name = "Amethyst NXM Handler";
            exec = "${amethyst}/bin/amethyst-mod-manager --nxm %u";
            noDisplay = true;
            mimeType = [ "x-scheme-handler/nxm" ];
          };
          mimeApps.defaultApplications = {
            "x-scheme-handler/nxm" = [ "amethyst-nxm.desktop" ];
          };
        };

        programs.mangohud = {
          enable = true;
          enableSessionWide = false;
          settings = {
            no_display = true;
            toggle_hud = "Shift_R+F12";
            fps_limit = "0,60,75,90,110,130,155";
            fps_limit_method = "late";
            toggle_fps_limit = "Shift_L+F1";
            show_fps_limit = true;
            horizontal = true;
            hud_compact = true;
            hud_no_margin = true;
            position = "top-left";
            font_size = 20;
            background_alpha = 0.4;
            round_corners = 4;
            fps = true;
            fps_metrics = "avg,0.01";
            frametime = true;
            frame_timing = true;
            gpu_stats = true;
            gpu_temp = true;
            gpu_power = true;
            gpu_core_clock = true;
            throttling_status = true;
            cpu_stats = true;
            cpu_temp = true;
            cpu_power = true;
            cpu_mhz = true;
            vram = true;
            ram = true;
            gamemode = true;
            present_mode = true;
          };
        };
      };
  };
}
