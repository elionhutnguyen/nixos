# aspects/media.nix
# Aspect: Cross-class PipeWire audio stack, MPV & MPRIS media controls
_: {
  den.aspects.media = {
    nixos = {
      security.rtkit.enable = true;

      services.pipewire = {
        enable = true;
        alsa = {
          enable = true;
          support32Bit = true;
        };
        pulse.enable = true;
        extraConfig.pipewire-pulse."90-block-source-volume" = {
          "pulse.rules" = [
            {
              matches = [
                { "application.name" = "Brave input"; }
                { "application.name" = "Chromium input"; }
                { "application.name" = "Google Chrome input"; }
                { "application.name" = "WEBRTC VoiceEngine"; }
                { "application.process.binary" = "~.*(brave|chromium|firefox|materialgram|electron).*"; }
              ];
              actions = {
                quirks = [ "block-source-volume" ];
              };
            }
          ];
        };
      };
    };

    homeManager =
      { pkgs, ... }:
      {
        programs = {
          mpv = {
            enable = true;
            scripts = with pkgs.mpvScripts; [
              uosc
              sponsorblock
            ];
            config = {
              profile = "high-quality";
              vo = "gpu-next";
              hwdec = "auto-safe";
              gpu-context = "wayland";
              ytdl-format = "bestvideo+bestaudio";
              cache = "yes";
              demuxer-max-bytes = 419430400;
              demuxer-max-back-bytes = 104857600;
              keep-open = "yes";
              save-position-on-quit = true;
              osc = "no";
              osd-bar = "no";
              target-colorspace-hint = "yes";
            };
          };

          wiremix.enable = true;
        };

        services.playerctld.enable = true;
        home.packages = with pkgs; [
          playerctl
          ffmpeg
        ];
      };
  };
}
