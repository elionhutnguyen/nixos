# aspects/gaming.nix
# Aspect: Gaming runtime & launchers
{ inputs, ... }:
{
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
      { pkgs, ... }:
      let
        pname = "leshade";
        version = "2.5.0";
        src = pkgs.fetchurl {
          url = "https://github.com/Ishidawg/LeShade/releases/download/${version}/LeShade-x86_64.AppImage";
          hash = "sha256-TwZAmBO/rgOkXD52Em3qwvt/mrgKleja3NlsW+QJFdk=";
        };
        appimageContents = pkgs.appimageTools.extract {
          inherit pname version src;
        };
        leshade = pkgs.appimageTools.wrapType2 {
          inherit pname version src;
          extraPkgs = p: [ p.wineWow64Packages.minimal ];
          extraInstallCommands = ''
            install -dm755 "$out/share/applications" "$out/share/icons"
            desktop_file=$(find "${appimageContents}" -maxdepth 1 -name '*.desktop' | head -n 1)
            if [ -n "$desktop_file" ]; then
              install -m644 "$desktop_file" "$out/share/applications/leshade.desktop"
              sed -i 's|^Exec=.*|Exec=leshade %U|' "$out/share/applications/leshade.desktop"
            fi
            if [ -d "${appimageContents}/usr/share/icons" ]; then
              cp -r "${appimageContents}/usr/share/icons/." "$out/share/icons/"
            else
              icon_file=$(find "${appimageContents}" -maxdepth 1 \( -name '*.png' -o -name '*.svg' \) | head -n 1)
              if [ -n "$icon_file" ]; then
                install -Dm644 "$icon_file" "$out/share/icons/hicolor/512x512/apps/leshade.''${icon_file##*.}"
              fi
            fi
          '';
        };
      in
      {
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
            inputs.amethyst-mod-manager.packages.${pkgs.stdenv.hostPlatform.system}.default
          ];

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
            font_size = 18;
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
