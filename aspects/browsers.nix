# aspects/browsers.nix
# Aspect: Brave Origin (managed policies + Wayland/WebRTC flags) & hardened Firefox
_: {
  den.aspects.browsers = {
    nixos = {
      environment.etc."brave/policies/managed/policies.json".text = builtins.toJSON {
        ExtensionInstallForcelist = [
          "hfjbmagddngcpeloejdejnfgbamkjaeg;https://clients2.google.com/service/update2/crx"
          "cnjifjpddelmedmihgijeibhnjfabmlf;https://clients2.google.com/service/update2/crx"
        ];
        BackgroundModeEnabled = false;
        DnsOverHttpsMode = "automatic";
        DnsOverHttpsTemplates = "https://cloudflare-dns.com/dns-query";
        HttpsOnlyMode = "force_balanced_enabled";
        MetricsReportingEnabled = false;
        SearchSuggestEnabled = false;
        NetworkPredictionOptions = 2;
        PromptForDownloadLocation = true;
        PasswordManagerEnabled = false;
        AutofillAddressEnabled = false;
        AutofillCreditCardEnabled = false;
        PaymentMethodQueryEnabled = false;
        DefaultNotificationsSetting = 2;
      };
    };

    homeManager =
      { pkgs, ... }:
      {
        home.packages = [
          (pkgs.brave-origin.override {
            commandLineArgs = "--disable-accelerated-video-encode --disable-features=WebRtcAllowInputVolumeAdjustment --enable-wayland-ime --wayland-text-input-version=3 --enable-features=BlockV8OptimizerOnUnfamiliarSites";
          })
        ];

        programs.firefox = {
          enable = true;
          policies = {
            HardwareAcceleration = true;
            DisableAppUpdate = true;
            DisableSystemAddonUpdate = true;
            DisableProfileRefresh = true;

            ExtensionSettings = {
              "vimium-c@gdh1995.cn" = {
                install_url = "https://addons.mozilla.org/firefox/downloads/latest/vimium-c/latest.xpi";
                installation_mode = "force_installed";
              };
              "uBlock0@raymondhill.net" = {
                install_url = "https://addons.mozilla.org/firefox/downloads/latest/ublock-origin/latest.xpi";
                installation_mode = "force_installed";
              };
              "clipper@obsidian.md" = {
                install_url = "https://addons.mozilla.org/firefox/downloads/latest/web-clipper-obsidian/latest.xpi";
                installation_mode = "force_installed";
              };
            };

            DisableTelemetry = true;
            DisableFirefoxStudies = true;
            DisablePocket = true;
            DisableFeedbackCommands = true;
            DontCheckDefaultBrowser = true;
            PromptForDownloadLocation = true;
            OfferToSaveLogins = false;
            PasswordManagerEnabled = false;

            OverrideFirstRunPage = "";
            OverridePostUpdatePage = "";
            NoDefaultBookmarks = true;
            DisableProfileImport = true;
            DisableSetDesktopBackground = true;

            SearchSuggestEnabled = false;
            FirefoxSuggest = {
              WebSuggestions = false;
              SponsoredSuggestions = false;
              ImproveSuggest = false;
              Locked = true;
            };
            FirefoxHome = {
              Search = true;
              TopSites = true;
              SponsoredTopSites = false;
              Highlights = true;
              Pocket = false;
              Stories = false;
              SponsoredPocket = false;
              SponsoredStories = false;
              Snippets = false;
              Locked = true;
            };
            UserMessaging = {
              ExtensionRecommendations = false;
              FeatureRecommendations = false;
              UrlbarInterventions = false;
              SkipOnboarding = true;
              MoreFromMozilla = false;
              FirefoxLabs = false;
              Locked = true;
            };

            SearchEngines = {
              Add = [
                {
                  Name = "Brave";
                  URLTemplate = "https://search.brave.com/search?q={searchTerms}";
                  Method = "GET";
                  IconURL = "https://search.brave.com/favicon.ico";
                  Alias = "brave";
                }
              ];
              Default = "Brave";
              Remove = [
                "Bing"
                "Amazon.com"
                "eBay"
              ];
            };

            HttpsOnlyMode = "force_enabled";
            PostQuantumKeyAgreementEnabled = true;
            DNSOverHTTPS = {
              Enabled = true;
              ProviderURL = "https://mozilla.cloudflare-dns.com/dns-query";
              Locked = true;
              Fallback = true;
            };

            EnableTrackingProtection = {
              Value = true;
              Locked = true;
              Cryptomining = true;
              Fingerprinting = true;
              EmailTracking = true;
              SuspectedFingerprinting = true;
              Category = "strict";
              BaselineExceptions = true;
              ConvenienceExceptions = true;
            };

            NetworkPrediction = false;
            GenerativeAI = {
              Enabled = false;
              Chatbot = false;
              LinkPreviews = false;
              TabGroups = false;
              Locked = true;
            };

            SanitizeOnShutdown = {
              Cache = true;
              FormData = true;
              History = false;
              Cookies = false;
              Sessions = false;
              SiteSettings = false;
              Locked = true;
            };
          };
        };
      };
  };
}
