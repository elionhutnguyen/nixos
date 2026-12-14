# aspects/brave.nix
# Aspect: Brave Origin browser with forced Vimium C policy & Wayland IME flags
_: {
  den.aspects.brave = {
    nixos = {
      environment.etc."brave/policies/managed/vimium-c.json".text = builtins.toJSON {
        ExtensionInstallForcelist = [
          "hfjbmagddngcpeloejdejnfgbamkjaeg;https://clients2.google.com/service/update2/crx"
        ];
      };
    };

    homeManager =
      { pkgs, ... }:
      {
        home.packages = [
          (pkgs.brave-origin.override {
            commandLineArgs = "--disable-accelerated-video-encode --enable-wayland-ime --wayland-text-input-version=3";
          })
        ];
      };
  };
}
