# aspects/nvidia-prime.nix
# Aspect: NVIDIA PRIME offload, VAAPI acceleration & fine-grained RTD3 power management
_: {
  den.aspects.nvidia-prime.nixos =
    { pkgs, ... }:
    let
      gpuStatus = pkgs.writeShellApplication {
        name = "gpu-status";
        runtimeInputs = [ pkgs.coreutils ];
        text = ''
          usage() {
            cat <<'EOF'
          Usage: gpu-status <igpu|dgpu> [-h|--help]

          Read iGPU/dGPU status from sysfs without waking a suspended NVIDIA dGPU.
          EOF
          }

          find_gpu_dir() {
            local target_vendor="$1"
            local d cls vendor
            for d in /sys/bus/pci/devices/*; do
              [[ -r "$d/vendor" && -r "$d/class" ]] || continue
              cls=$(<"$d/class")
              case "$cls" in
                0x03*)
                  vendor=$(<"$d/vendor")
                  if [[ "$vendor" == "$target_vendor" ]]; then
                    printf '%s\n' "$d"
                    return 0
                  fi
                  ;;
              esac
            done
            return 1
          }

          trim() {
            local s="$1"
            s="''${s#"''${s%%[![:space:]]*}"}"
            s="''${s%"''${s##*[![:space:]]}"}"
            printf '%s' "$s"
          }

          case "''${1:-}" in
            -h|--help)
              usage
              exit 0
              ;;
            igpu)
              if ! dev_dir=$(find_gpu_dir "0x1002"); then
                printf 'n/a\n'
                exit 0
              fi
              if [[ -r "$dev_dir/gpu_busy_percent" ]]; then
                pct=$(trim "$(<"$dev_dir/gpu_busy_percent")")
                if [[ -n "$pct" ]]; then
                  printf '%s%%\n' "$pct"
                  exit 0
                fi
              fi
              printf 'n/a\n'
              ;;
            dgpu)
              if ! dev_dir=$(find_gpu_dir "0x10de"); then
                printf 'n/a\n'
                exit 0
              fi
              if [[ ! -r "$dev_dir/power/runtime_status" ]]; then
                printf 'n/a\n'
                exit 0
              fi
              status=$(trim "$(<"$dev_dir/power/runtime_status")")
              case "$status" in
                suspended)
                  printf 'zzz\n'
                  ;;
                active)
                  if command -v nvidia-smi >/dev/null 2>&1; then
                    pct=$(nvidia-smi --query-gpu=utilization.gpu --format=csv,noheader,nounits 2>/dev/null | head -n 1 || true)
                    pct=$(trim "$pct")
                    if [[ "$pct" =~ ^[0-9]+$ ]]; then
                      printf '%s%%\n' "$pct"
                      exit 0
                    fi
                  fi
                  printf 'ON\n'
                  ;;
                "")
                  printf 'n/a\n'
                  ;;
                *)
                  printf '%s\n' "$status"
                  ;;
              esac
              ;;
            *)
              usage >&2
              exit 1
              ;;
          esac
        '';
      };
    in
    {
      environment.systemPackages = [ gpuStatus ];

      hardware = {
        enableRedistributableFirmware = true;

        graphics = {
          enable = true;
          enable32Bit = true;
          extraPackages = with pkgs; [
            nvidia-vaapi-driver
          ];
        };

        nvidia = {
          modesetting.enable = true;
          powerManagement = {
            enable = true;
            finegrained = true;
          };
          open = true;

          prime.offload = {
            enable = true;
            enableOffloadCmd = true;
          };
        };
      };

      services.xserver.videoDrivers = [ "nvidia" ];
    };
}
