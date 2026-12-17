# aspects/nvidia-prime.nix
# Aspect: NVIDIA PRIME offload, VAAPI acceleration & fine-grained RTD3 power management
_: {
  den.aspects.nvidia-prime.nixos =
    { config, pkgs, ... }:
    let
      gpuStatus = pkgs.writeShellApplication {
        name = "gpu-status";
        runtimeInputs = [ pkgs.coreutils ];
        runtimeEnv = {
          AMDGPU_BUS_ID = config.hardware.nvidia.prime.amdgpuBusId;
          NVIDIA_BUS_ID = config.hardware.nvidia.prime.nvidiaBusId;
        };
        text = ''
          usage() {
            cat <<'EOF'
          Usage: gpu-status <igpu|dgpu> [-h|--help]

          Read iGPU/dGPU usage and temperature without waking a suspended NVIDIA dGPU.
          EOF
          }

          bus_id_to_sysfs() {
            local raw="$1"
            local body bus_dom dev fn bus dom=0
            [[ -n "$raw" ]] || return 1
            body="''${raw#PCI:}"
            IFS=':' read -r bus_dom dev fn <<< "$body"
            [[ -n "$bus_dom" && -n "$dev" && -n "$fn" ]] || return 1
            if [[ "$bus_dom" == *@* ]]; then
              bus="''${bus_dom%%@*}"
              dom="''${bus_dom#*@}"
            else
              bus="$bus_dom"
            fi
            [[ "$dom" =~ ^[0-9]+$ && "$bus" =~ ^[0-9]+$ && "$dev" =~ ^[0-9]+$ && "$fn" =~ ^[0-9]+$ ]] || return 1
            printf '/sys/bus/pci/devices/%04x:%02x:%02x.%x\n' "$((10#$dom))" "$((10#$bus))" "$((10#$dev))" "$((10#$fn))"
          }

          find_gpu_dir() {
            local target_vendor="$1"
            local fast_path="" d cls vendor
            case "$target_vendor" in
              0x1002) fast_path=$(bus_id_to_sysfs "''${AMDGPU_BUS_ID:-}" || true) ;;
              0x10de) fast_path=$(bus_id_to_sysfs "''${NVIDIA_BUS_ID:-}" || true) ;;
            esac
            if [[ -n "$fast_path" && -r "$fast_path/vendor" && -r "$fast_path/class" ]]; then
              cls=$(<"$fast_path/class")
              if [[ "$cls" == 0x03* && $(<"$fast_path/vendor") == "$target_vendor" ]]; then
                printf '%s\n' "$fast_path"
                return 0
              fi
            fi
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

          read_hwmon_temp() {
            local dev_dir="$1"
            local f raw
            for f in "$dev_dir"/hwmon/hwmon*/temp1_input; do
              if [[ -r "$f" ]]; then
                raw=$(cat "$f" 2>/dev/null || true)
                raw=$(trim "$raw")
                if [[ "$raw" =~ ^[0-9]+$ ]]; then
                  printf '%d°C' "$(( raw / 1000 ))"
                  return 0
                fi
              fi
            done
            return 1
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
              pct="n/a"
              if [[ -r "$dev_dir/gpu_busy_percent" ]]; then
                raw_busy=$(cat "$dev_dir/gpu_busy_percent" 2>/dev/null || true)
                busy=$(trim "$raw_busy")
                if [[ "$busy" =~ ^[0-9]+$ ]] && (( busy >= 0 && busy <= 100 )); then
                  pct="''${busy}%"
                fi
              fi
              if [[ "$pct" == "n/a" && -r "$dev_dir/pp_dpm_sclk" ]]; then
                min=""
                max=""
                cur=""
                while IFS= read -r line; do
                  if [[ "$line" =~ ([0-9]+)[Mm][Hh][Zz] ]]; then
                    mhz="''${BASH_REMATCH[1]}"
                    if [[ -z "$min" || "$mhz" -lt "$min" ]]; then min="$mhz"; fi
                    if [[ -z "$max" || "$mhz" -gt "$max" ]]; then max="$mhz"; fi
                    if [[ "$line" == *"*"* ]]; then cur="$mhz"; fi
                  fi
                done <"$dev_dir/pp_dpm_sclk"
                if [[ -n "$cur" && -n "$min" && -n "$max" && "$max" -gt "$min" ]]; then
                  pct="$(( (cur - min) * 100 / (max - min) ))%"
                fi
              fi
              temp=$(read_hwmon_temp "$dev_dir" || true)
              if [[ -n "$temp" ]]; then
                printf '%s %s\n' "$pct" "$temp"
              else
                printf '%s\n' "$pct"
              fi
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
              raw_status=$(cat "$dev_dir/power/runtime_status" 2>/dev/null || true)
              status=$(trim "$raw_status")
              case "$status" in
                suspended)
                  printf '0%%\n'
                  ;;
                active)
                  if command -v nvidia-smi >/dev/null 2>&1; then
                    raw_nv=$(nvidia-smi --query-gpu=utilization.gpu,temperature.gpu --format=csv,noheader,nounits 2>/dev/null || true)
                    first_line="''${raw_nv%%$'\n'*}"
                    raw_util=""
                    raw_temp=""
                    IFS=',' read -r raw_util raw_temp <<< "$first_line" || true
                    util=$(trim "$raw_util")
                    temp=$(trim "$raw_temp")
                    if [[ "$util" =~ ^[0-9]+$ && "$temp" =~ ^[0-9]+(\.[0-9]+)?$ ]]; then
                      temp_int=$(LC_ALL=C printf '%.0f' "$temp")
                      printf '%s%% %s°C\n' "$util" "$temp_int"
                      exit 0
                    elif [[ "$util" =~ ^[0-9]+$ ]]; then
                      printf '%s%%\n' "$util"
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
