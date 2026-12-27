# Declarative RTL8852BD (0bda:b853, rom_version=3 / eco4) Bluetooth driver & firmware for LOQ
{ inputs }:
{ config, pkgs, ... }:
let
  kernel = config.boot.kernelPackages.kernel;
  moduleBuildDir = "${kernel.dev}/lib/modules/${kernel.modDirVersion}/build";

  rtl8852bdModule = kernel.stdenv.mkDerivation {
    pname = "rtl8852bd-bt";
    version = "unstable";
    src = "${inputs.rtl8852bd-bt}/src";

    nativeBuildInputs = kernel.moduleBuildDependencies;
    hardeningDisable = [
      "pic"
      "format"
    ];

    makeFlags = config.boot.kernelPackages.kernelModuleMakeFlags ++ [
      "INSTALL_MOD_PATH=${placeholder "out"}"
      "INSTALL_MOD_DIR=updates"
      "DEPMOD=true"
    ];

    preBuild = ''
      makeFlagsArray+=(
        "-C" "${moduleBuildDir}"
        "M=$PWD"
      )
    '';

    buildFlags = [ "modules" ];
    installTargets = [ "modules_install" ];
  };

  driverExe = pkgs.fetchurl {
    url = "https://download.lenovo.com/consumer/mobiles/53lo030fqufmvnj0.exe";
    hash = "sha256-A68oT5OqLimSxvRxRvqfiLZfiscJ3wfG4UAAR44OsjM=";
  };

  rtl8852bdFirmware =
    pkgs.runCommand "rtl8852bd-bt-firmware"
      {
        nativeBuildInputs = [
          (pkgs.innoextract.override { withGog = false; })
          pkgs.python3
        ];
      }
      ''
        innoextract -s -d work "${driverExe}"
        dat="$(find work -type f -iname 'rtl8852bd_mp_chip_new.dat' | head -n1)"
        if [ -z "$dat" ]; then
          echo "ERROR: rtl8852bd_mp_chip_new.dat not found in ${driverExe}" >&2
          exit 1
        fi
        mkdir -p "$out/lib/firmware/rtl_bt"
        python3 "${inputs.rtl8852bd-bt}/extract-firmware.py" \
          "$dat" -o "$out/lib/firmware/rtl_bt/rtl8852bd_eco4.bin"
      '';
in
{
  boot.extraModulePackages = [ rtl8852bdModule ];
  hardware.firmware = [ rtl8852bdFirmware ];
}
