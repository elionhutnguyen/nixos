# aspects/locale.nix
# Aspect: Cross-class localization & CJK/Vietnamese input method
_:
let
  defaultLocale = "en_GB.UTF-8";
in
{
  den.aspects.locale = {
    nixos =
      { pkgs, ... }:
      {
        time.timeZone = "Asia/Taipei";

        location.provider = "geoclue2";
        services.geoclue2 = {
          enable = true;
          enableDemoAgent = true;
        };
        environment.systemPackages = [ pkgs.tzupdate ];

        i18n = {
          inherit defaultLocale;
          extraLocales = [
            "ja_JP.UTF-8/UTF-8"
            "zh_TW.UTF-8/UTF-8"
          ];
          extraLocaleSettings = {
            LC_ADDRESS = defaultLocale;
            LC_IDENTIFICATION = defaultLocale;
            LC_MEASUREMENT = defaultLocale;
            LC_MONETARY = defaultLocale;
            LC_NAME = defaultLocale;
            LC_NUMERIC = defaultLocale;
            LC_PAPER = defaultLocale;
            LC_TELEPHONE = defaultLocale;
            LC_TIME = defaultLocale;
          };

          inputMethod = {
            enable = true;
            type = "fcitx5";
            fcitx5 = {
              waylandFrontend = true;
              addons = with pkgs; [
                fcitx5-bamboo
                qt6Packages.fcitx5-chinese-addons
                qt6Packages.fcitx5-configtool
                fcitx5-gtk
              ];
            };
          };
        };
      };

    homeManager = {
      xdg.configFile = {
        "fcitx5/profile" = {
          force = true;
          text = ''
            [Groups/0]
            Name=Default
            Default Layout=us
            DefaultIM=bamboo

            [Groups/0/Items/0]
            Name=keyboard-us

            [Groups/0/Items/1]
            Name=bamboo

            [Groups/0/Items/2]
            Name=pinyin

            [GroupOrder]
            0=Default
          '';
        };

        "fcitx5/conf/bamboo.conf" = {
          force = true;
          text = ''
            InputMethod="Telex 2"
            SpellCheck=False
            DisplayUnderline=False
            AutoNonVnRestore=False
          '';
        };

        "fcitx5/conf/chttrans.conf" = {
          force = true;
          text = ''
            OpenCCS2TProfile=s2tw.json

            [EnabledIM]
            0=pinyin
          '';
        };

        "fcitx5/conf/classicui.conf" = {
          force = true;
          text = ''
            Vertical Candidate List=True
            Font="Sans 18"
            UseDarkTheme=True
          '';
        };

        "fcitx5/conf/imselector.conf" = {
          force = true;
          text = ''
            [SwitchKeyLocal]
            0=Control+Alt+E
            1=Control+Alt+V
            2=Control+Alt+C
          '';
        };

        "fcitx5/conf/pinyin.conf" = {
          force = true;
          text = ''
            PageSize=9
            CloudPinyinEnabled=False
            PreeditMode="Commit preview"
            PinyinInPreedit=True
            Prediction=True
            FirstRun=False
          '';
        };
      };
    };
  };
}
