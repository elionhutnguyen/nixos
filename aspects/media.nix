# aspects/media.nix
# Aspect: Cross-class PipeWire audio stack, MPV & MPRIS media controls
_: {
  den.aspects.media = {
    nixos =
      { pkgs, ... }:
      {
        security.rtkit.enable = true;

        services.pipewire = {
          enable = true;
          alsa = {
            enable = true;
            support32Bit = true;
          };
          pulse.enable = true;
          extraLadspaPackages = [ pkgs.rnnoise-plugin ];
          extraConfig = {
            pipewire."99-input-denoising" = {
              "context.modules" = [
                {
                  name = "libpipewire-module-filter-chain";
                  args = {
                    "node.description" = "Noise Canceling Mic";
                    "media.name" = "Noise Canceling Mic";
                    "filter.graph" = {
                      nodes = [
                        {
                          type = "ladspa";
                          name = "rnnoise";
                          plugin = "librnnoise_ladspa";
                          label = "noise_suppressor_mono";
                          control = {
                            "VAD Threshold (%)" = 50.0;
                          };
                        }
                      ];
                    };
                    "capture.props" = {
                      "node.name" = "capture.rnnoise_source";
                      "node.passive" = true;
                      "audio.rate" = 48000;
                    };
                    "playback.props" = {
                      "node.name" = "rnnoise_source";
                      "media.class" = "Audio/Source";
                      "audio.rate" = 48000;
                    };
                  };
                }
              ];
            };
            pipewire-pulse."90-block-source-volume" = {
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
              thumbfast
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
          yt-dlp.enable = true;
        };

        services.playerctld.enable = true;
        home.packages = with pkgs; [
          playerctl
          ffmpeg
        ];
      };
  };
}
