# hosts/loq/_rtl8852bd-bt.nix
# Declarative patched btrtl kernel module & firmware for RTL8852BD (0bda:b853, rom_version=3)
{ inputs }:
{ config, pkgs, ... }:
let
  inherit (config.boot.kernelPackages) kernel;

  rtl8852bdModule = kernel.stdenv.mkDerivation {
    pname = "rtl8852bd-bt";
    version = "unstable";
    src = "${inputs.rtl8852bd-bt}/src";

    nativeBuildInputs = kernel.moduleBuildDependencies;
    hardeningDisable = [
      "pic"
      "format"
    ];

    buildPhase = ''
      make -C ${kernel.dev}/lib/modules/${kernel.modDirVersion}/build M=$(pwd) modules
    '';

    installPhase = ''
      install -Dm644 btrtl.ko "$out/lib/modules/${kernel.modDirVersion}/updates/btrtl.ko"
    '';
  };

  driverExe = pkgs.fetchurl {
    url = "https://download.lenovo.com/consumer/mobiles/53lo030fqufmvnj0.exe";
    hash = "sha256-A68oT5OqLimSxvRxRvqfiLZfiscJ3wfG4UAAR44OsjM=";
  };

  rtl8852bdFirmware =
    pkgs.runCommand "rtl8852bd-bt-firmware"
      {
        nativeBuildInputs = [
          pkgs.innoextract
          pkgs.python3
        ];
      }
      ''
        mkdir -p work
        innoextract -s -d work "${driverExe}"
        dat=$(find work -type f -name 'rtl8852bd_mp_chip_new.dat' -print -quit)
        if [ -z "$dat" ]; then
          echo "rtl8852bd-bt-firmware: rtl8852bd_mp_chip_new.dat not found in extracted driver" >&2
          exit 1
        fi
        mkdir -p "$out/lib/firmware/rtl_bt"
        python3 ${inputs.rtl8852bd-bt}/extract-firmware.py "$dat" -o "$out/lib/firmware/rtl_bt/rtl8852bd_eco4.bin"
      '';
in
{
  boot.extraModulePackages = [ rtl8852bdModule ];
  hardware.firmware = [ rtl8852bdFirmware ];
}
