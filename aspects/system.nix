# aspects/system.nix
# Aspect: Core kernel, bootloader, Nix daemon, storage/sync, zram, sysctl, earlyoom, journald, NetworkManager, Bluetooth, power, Waydroid & Ananicy
{ inputs, lib, ... }:
{
  den.aspects.system = {
    nixos =
      { lib, pkgs, ... }:
      {
        imports = [ inputs.blip.nixosModules.default ];

        nixpkgs.config.allowUnfree = true;

        boot = {
          kernelPackages = pkgs.linuxPackages;
          loader = {
            systemd-boot = {
              enable = true;
              configurationLimit = 10;
            };
            efi.canTouchEfiVariables = true;
          };
          tmp = {
            useTmpfs = true;
            tmpfsSize = "50%";
          };
          kernel.sysctl = {
            "vm.swappiness" = 100;
            "vm.page-cluster" = 0;
            "kernel.dmesg_restrict" = 1;
            "kernel.kptr_restrict" = 2;
            "net.ipv4.tcp_syncookies" = 1;
            "net.ipv4.conf.all.rp_filter" = 2;
            "net.ipv4.conf.default.rp_filter" = 2;
          };
          extraModprobeConfig = ''
            options btusb enable_autosuspend=0
          '';
        };

        programs = {
          command-not-found.enable = false;
          blip.enable = true;

          nix-ld = {
            enable = true;
            libraries = with pkgs; [
              stdenv.cc.cc
              zlib
              zstd
              glib
              libGL
              openssl
            ];
          };

          nh = {
            enable = true;
            clean = {
              enable = true;
              dates = "weekly";
              extraArgs = "--keep-since 7d --keep 5";
            };
          };
        };

        nix = {
          package = pkgs.nixVersions.stable;
          channel.enable = false;
          registry.nixpkgs.flake = inputs.nixpkgs;

          settings = {
            experimental-features = [
              "nix-command"
              "flakes"
            ];
            use-xdg-base-directories = true;
            trusted-users = [ "root" ];
            min-free = 5368709120; # 5 GiB
            max-free = 16106127360; # 15 GiB
            extra-substituters = [ "https://cache.nixos-cuda.org" ];
            extra-trusted-public-keys = [
              "cache.nixos-cuda.org:74DUi4Ye579gUqzH4ziL9IyiJBlDpMRn9MBN8oNan9M="
            ];
          };

          optimise = {
            automatic = true;
            dates = "weekly";
          };
        };

        environment.etc."xdg/autostart/net.blip.Blip.desktop".enable = lib.mkForce false;

        fileSystems."/".options = [ "noatime" ];

        networking = {
          nftables.enable = true;
          networkmanager = {
            enable = true;
            wifi.powersave = false;
            settings.connection."connection.mdns" = 2;
          };
          firewall = {
            checkReversePath = "loose";
            allowedUDPPorts = [ 5353 ];
            extraInputRules = ''
              ip saddr 10.42.0.0/24 meta l4proto { tcp, udp } th dport 53 accept
              ip saddr 10.42.0.0/24 udp dport 67 accept
              ip saddr 0.0.0.0 ip daddr 255.255.255.255 udp sport 68 udp dport 67 accept
            '';
          };
        };

        hardware.bluetooth = {
          enable = true;
          powerOnBoot = true;
          settings = {
            General = {
              FastConnectable = true;
              JustWorksRepairing = "confirm";
            };
          };
          input = {
            General = {
              UserspaceHID = true;
              IdleTimeout = 0;
            };
          };
        };

        security.sudo.execWheelOnly = true;

        systemd = {
          coredump.enable = false;
          oomd.enable = false;
          services.waydroid-container.wantedBy = lib.mkForce [ ];
        };

        zramSwap = {
          enable = true;
          algorithm = "zstd";
          memoryPercent = 50;
          priority = 100;
        };

        services = {
          udisks2.enable = true;
          gvfs.enable = true;
          syncthing = {
            enable = true;
            group = "users";
            openDefaultPorts = true;
          };

          power-profiles-daemon.enable = true;
          upower.enable = true;

          logind.settings.Login = {
            HandleLidSwitch = "suspend";
            HandleLidSwitchExternalPower = "ignore";
            HandleLidSwitchDocked = "ignore";
          };

          fstrim.enable = true;
          fwupd.enable = true;
          resolved = {
            enable = true;
            settings.Resolve = {
              FallbackDNS = [
                "1.1.1.1"
                "9.9.9.9"
              ];
              DNSOverTLS = "opportunistic";
              MulticastDNS = "yes";
            };
          };
          openssh = {
            enable = true;
            openFirewall = true;
            startWhenNeeded = true;
            settings = {
              PasswordAuthentication = false;
              KbdInteractiveAuthentication = false;
              PermitRootLogin = "no";
            };
          };
          journald.settings.Journal = {
            SystemMaxUse = "500M";
            SystemMaxFiles = 5;
          };
          ananicy = {
            enable = true;
            package = pkgs.ananicy-cpp;
            rulesProvider = pkgs.ananicy-rules-cachyos;
          };
          earlyoom = {
            enable = true;
            freeMemThreshold = 5;
            freeSwapThreshold = 50;
            extraArgs = [
              "--avoid"
              "(^|/)(umbriel|noctalia|wezterm|nvim)$"
              "--prefer"
              "(^|/)(brave|\\.brave-origin-w|firefox|cc1plus|rustc|nix)$"
            ];
          };
        };
        virtualisation = {
          podman = {
            enable = true;
            dockerCompat = true;
          };
          waydroid = {
            enable = true;
            package = pkgs.waydroid-nftables;
          };
        };
      };

    homeManager =
      { pkgs, ... }:
      {
        home.packages = with pkgs; [
          rclone
          restic
        ];
      };

    includes = [
      (
        { host, ... }:
        let
          userNames = builtins.attrNames host.users;
          primaryUser = builtins.head userNames;
        in
        lib.optionalAttrs (userNames != [ ]) {
          nixos = {
            services.openssh.settings.AllowUsers = userNames;
            programs.nh.flake = "/home/${primaryUser}/workspace/nixos";
            services.syncthing = {
              user = primaryUser;
              dataDir = "/home/${primaryUser}/documents";
              configDir = "/home/${primaryUser}/.config/syncthing";
            };
          };
        }
      )
    ];
  };
}
