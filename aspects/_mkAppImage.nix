# aspects/_mkAppImage.nix
# Helper: extract and wrap an AppImage with desktop file Exec= rewriting and icon installation.
{ pkgs }:
{
  pname,
  version,
  url,
  hash,
  extraPkgs ? (_: [ ]),
  execArgs ? "",
  dwarfs ? false,
}:
let
  src = pkgs.fetchurl {
    inherit url hash;
  };
  appimageContents =
    if dwarfs then
      pkgs.runCommand "${pname}-${version}-extracted"
        {
          nativeBuildInputs = [ pkgs.dwarfs ];
        }
        ''
          mkdir -p "$out"
          dwarfsextract --image-offset=auto -i "${src}" -o "$out"
        ''
    else
      pkgs.appimageTools.extract {
        inherit pname version src;
      };
  execLine = "Exec=${pname}${if execArgs != "" then " ${execArgs}" else ""} %U";
in
pkgs.appimageTools.wrapAppImage {
  inherit
    pname
    version
    extraPkgs
    ;
  contents = appimageContents;
  extraInstallCommands = ''
    install -dm755 "$out/share/applications" "$out/share/icons"
    desktop_file=$(find "${appimageContents}" -maxdepth 1 -name '*.desktop' | head -n 1 || true)
    if [ -n "$desktop_file" ]; then
      install -m644 "$desktop_file" "$out/share/applications/${pname}.desktop"
      sed -i -e 's|^Exec=.*|${execLine}|' -e '/^TryExec=/d' "$out/share/applications/${pname}.desktop"
    fi
    if [ -d "${appimageContents}/usr/share/icons" ]; then
      cp -r "${appimageContents}/usr/share/icons/." "$out/share/icons/"
    else
      icon_file=$(find "${appimageContents}" -maxdepth 1 \( -name '*.png' -o -name '*.svg' \) | head -n 1 || true)
      if [ -n "$icon_file" ]; then
        install -Dm644 "$icon_file" "$out/share/icons/hicolor/512x512/apps/${pname}.''${icon_file##*.}"
      fi
    fi
  '';
}
