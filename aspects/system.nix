# aspects/system.nix
# Aspect: Core kernel, bootloader, zram, sysctl, earlyoom, journald, NetworkManager, Bluetooth, power, Waydroid & Ananicy
_: {
  den.aspects.system.nixos =
    { lib, pkgs, ... }:
    {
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

      networking = {
        networkmanager = {
          enable = true;
          wifi.powersave = false;
          settings.connection."connection.mdns" = 2;
        };
        firewall = {
          allowedUDPPorts = [ 5353 ];
          extraCommands = ''
            iptables -A nixos-fw -s 10.42.0.0/24 -p udp --dport 53 -j nixos-fw-accept
            iptables -A nixos-fw -s 10.42.0.0/24 -p udp --dport 67 -j nixos-fw-accept
            iptables -A nixos-fw -s 10.42.0.0/24 -p tcp --dport 53 -j nixos-fw-accept
            iptables -A nixos-fw -s 0.0.0.0/32 -d 255.255.255.255/32 -p udp --sport 68 --dport 67 -j nixos-fw-accept
          '';
          extraStopCommands = ''
            iptables -D nixos-fw -s 10.42.0.0/24 -p udp --dport 53 -j nixos-fw-accept 2>/dev/null || true
            iptables -D nixos-fw -s 10.42.0.0/24 -p udp --dport 67 -j nixos-fw-accept 2>/dev/null || true
            iptables -D nixos-fw -s 10.42.0.0/24 -p tcp --dport 53 -j nixos-fw-accept 2>/dev/null || true
            iptables -D nixos-fw -s 0.0.0.0/32 -d 255.255.255.255/32 -p udp --sport 68 --dport 67 -j nixos-fw-accept 2>/dev/null || true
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

      users.users.elio.openssh.authorizedKeys.keys = [
        "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIO03DgGdqhqwUPXMs806wLc53WEC7Wbe6ixNXDdgBGdm elionhutnguyen"
      ];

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
            AllowUsers = [ "elio" ];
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
            "(^|/)(umbriel|noctalia|wezterm|foot|nvim)$"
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
}
