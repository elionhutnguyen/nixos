# aspects/brave.nix
# Aspect: Brave Origin browser with forced extensions (Vimium C, Obsidian Web Clipper) & Wayland/WebRTC flags
_: {
  den.aspects.brave = {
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
      };
  };
}
