# aspects/system.nix
# Aspect: Core kernel, bootloader, zram, sysctl, earlyoom, journald, NetworkManager, Bluetooth & Ananicy
_: {
  den.aspects.system.nixos =
    { pkgs, ... }:
    let
      dl = pkgs.writeShellApplication {
        name = "dl";
        runtimeInputs = with pkgs; [
          iproute2
          aria2
          gawk
          coreutils
        ];
        text = ''
          usage() {
            cat <<'EOF'
          Usage:
            dl <url> [aria2c-args...]         Download via default route (aria2c -c -x 16 -s 16 -k 1M)
            dl eth <url> [aria2c-args...]     Bind aria2c to active Ethernet (en*, table 201)
            dl wifi <url> [aria2c-args...]    Bind aria2c to active Wi-Fi (wl*, table 200)
            dl net [status]                   Show active eth/wifi interfaces, gateways & policy tables
            sudo dl net on                    Enable dual-network source routing (tables 200 & 201)
            sudo dl net off                   Clear dual-network policy rules and tables 200 & 201
            dl -h | --help                    Show this help message
          EOF
          }

          aria2_defaults=(
            -c
            -x 16
            -s 16
            -k 1M
            --file-allocation=falloc
          )

          find_iface_info() {
            local prefix="$1"
            ip -o -4 addr show up scope global 2>/dev/null | awk -v pfx="$prefix" '
              {
                iface = $2
                sub(/@.*/, "", iface)
                if (index(iface, pfx) == 1) {
                  ip = $4
                  sub(/\/.*/, "", ip)
                  print iface "\t" ip
                  exit
                }
              }
            '
          }

          find_gateway() {
            local iface="$1"
            ip -4 route show default dev "$iface" 2>/dev/null | awk '
              /^default/ {
                for (i = 1; i <= NF; i++) {
                  if ($i == "via" && (i + 1) <= NF) {
                    print $(i + 1)
                    exit
                  }
                }
              }
            '
          }

          find_subnet() {
            local iface="$1"
            ip -4 route show dev "$iface" proto kernel scope link 2>/dev/null | awk '{ print $1; exit }'
          }

          table_active() {
            local table="$1"
            ip -4 route show table "$table" 2>/dev/null | grep -q '^default '
          }

          clear_table() {
            local table="$1"
            while ip -4 rule del table "$table" 2>/dev/null; do
              :
            done
            ip -4 route flush table "$table" 2>/dev/null || true
          }

          setup_table() {
            local label="$1"
            local prefix="$2"
            local table="$3"
            local info iface ip gw subnet

            info=$(find_iface_info "$prefix")
            if [[ -z "$info" ]]; then
              printf 'dl net on: %s (%s*) not connected; skipped table %s.\n' "$label" "$prefix" "$table"
              return 0
            fi
            IFS=$'\t' read -r iface ip <<< "$info"
            gw=$(find_gateway "$iface")
            if [[ -z "$gw" ]]; then
              printf 'dl net on: %s (%s, %s) has no default gateway; skipped table %s.\n' "$label" "$iface" "$ip" "$table"
              return 0
            fi
            subnet=$(find_subnet "$iface")
            if [[ -n "$subnet" ]]; then
              ip -4 route replace "$subnet" dev "$iface" src "$ip" table "$table"
            fi
            ip -4 route replace default via "$gw" dev "$iface" table "$table"
            ip -4 rule add from "$ip/32" table "$table" priority "$table"
            printf 'dl net on: %s (%s, %s via %s) -> table %s active.\n' "$label" "$iface" "$ip" "$gw" "$table"
          }

          show_net_status() {
            local label prefix table info iface ip gw state
            for entry in "eth:en:201" "wifi:wl:200"; do
              IFS=':' read -r label prefix table <<< "$entry"
              info=$(find_iface_info "$prefix")
              if [[ -n "$info" ]]; then
                IFS=$'\t' read -r iface ip <<< "$info"
                gw=$(find_gateway "$iface")
              else
                iface="none"
                ip="-"
                gw="-"
              fi
              if table_active "$table"; then
                state="active"
              else
                state="inactive"
              fi
              printf '%-4s  iface=%-14s ip=%-16s gw=%-16s table %s=%s\n' \
                "$label" "$iface" "$ip" "''${gw:--}" "$table" "$state"
            done
          }

          if (( $# == 0 )); then
            usage >&2
            exit 1
          fi

          case "$1" in
            -h|--help)
              usage
              exit 0
              ;;
            net)
              shift
              sub="''${1:-status}"
              case "$sub" in
                status)
                  show_net_status
                  ;;
                on)
                  if (( EUID != 0 )); then
                    printf 'Run: sudo dl net on\n' >&2
                    exit 1
                  fi
                  clear_table 200
                  clear_table 201
                  setup_table "wifi" "wl" 200
                  setup_table "eth" "en" 201
                  ;;
                off)
                  if (( EUID != 0 )); then
                    printf 'Run: sudo dl net off\n' >&2
                    exit 1
                  fi
                  clear_table 200
                  clear_table 201
                  printf 'dl net off: cleared policy tables 200 and 201.\n'
                  ;;
                *)
                  printf 'dl net: unknown action: %s\n' "$sub" >&2
                  usage >&2
                  exit 1
                  ;;
              esac
              ;;
            eth|wifi)
              mode="$1"
              shift
              if (( $# == 0 )); then
                usage >&2
                exit 1
              fi
              if [[ "$mode" == "eth" ]]; then
                prefix="en"
                table=201
              else
                prefix="wl"
                table=200
              fi
              info=$(find_iface_info "$prefix")
              if [[ -z "$info" ]]; then
                printf 'dl %s: no active %s* interface with an IPv4 address.\n' "$mode" "$prefix" >&2
                exit 1
              fi
              IFS=$'\t' read -r _iface ip <<< "$info"
              if ! table_active "$table"; then
                printf 'dl %s: policy table %s is not active. Run: sudo dl net on\n' "$mode" "$table" >&2
                exit 1
              fi
              exec aria2c "''${aria2_defaults[@]}" --interface="$ip" "$@"
              ;;
            *)
              exec aria2c "''${aria2_defaults[@]}" "$@"
              ;;
          esac
        '';
      };
    in
    {
      environment.systemPackages = [ dl ];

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
        };
        firewall = {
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
      };

      zramSwap = {
        enable = true;
        algorithm = "zstd";
        memoryPercent = 50;
        priority = 100;
      };

      services = {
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
            MulticastDNS = "no";
          };
        };
        avahi = {
          enable = true;
          nssmdns4 = true;
          openFirewall = true;
          publish = {
            enable = true;
            addresses = true;
          };
        };
        openssh = {
          enable = true;
          openFirewall = true;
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
            "(^|/)(umbriel|noctalia|wezterm|foot|nvim)$"
            "--prefer"
            "(^|/)(brave|firefox|cc1plus|rustc|nix)$"
          ];
        };
      };
    };
}
