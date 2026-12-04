# aspects/cli-tools.nix
# Aspect: Core CLI search, Yazi file manager, system monitor, Nix linters & hardware diagnostics
_: {
  den.aspects.cli-tools.homeManager =
    { lib, pkgs, ... }:
    let
      copyUri = pkgs.writeShellScript "yazi-copy-uri" ''
        [ "$#" -gt 0 ] || exit 0
        ${lib.getExe pkgs.python3} -c 'import pathlib, sys; sys.stdout.write("\r\n".join(pathlib.Path(p).absolute().as_uri() for p in sys.argv[1:]) + "\r\n")' "$@" \
          | ${lib.getExe' pkgs.wl-clipboard "wl-copy"} -t text/uri-list
      '';
    in
    {
      programs = {
        ripgrep.enable = true;
        fd.enable = true;
        btop.enable = true;
        bat.enable = true;
        yazi = {
          enable = true;
          shellWrapperName = "y";
          package = pkgs.yazi.override {
            _7zz = pkgs._7zz-rar;
          };
          settings = {
            opener = {
              edit = [
                {
                  run = "nvim %s";
                  block = true;
                  desc = "Neovim";
                  for = "unix";
                }
              ];
              vscode = [
                {
                  run = "code %s";
                  orphan = true;
                  desc = "VS Code";
                  for = "unix";
                }
              ];
              visidata = [
                {
                  run = "vd %s";
                  block = true;
                  desc = "VisiData";
                  for = "unix";
                }
              ];
              pdf = [
                {
                  run = "sioyek %s";
                  orphan = true;
                  desc = "Sioyek";
                  for = "unix";
                }
              ];
              browser = [
                {
                  run = "firefox %s";
                  orphan = true;
                  desc = "Firefox";
                  for = "unix";
                }
              ];
              image = [
                {
                  run = "swayimg %s";
                  orphan = true;
                  desc = "Swayimg";
                  for = "unix";
                }
              ];
              annotate = [
                {
                  run = "satty -f %s1 --copy-command wl-copy";
                  orphan = true;
                  desc = "Satty (Annotate)";
                  for = "unix";
                }
              ];
              play = [
                {
                  run = "mpv %s";
                  orphan = true;
                  desc = "MPV";
                  for = "unix";
                }
              ];
              office = [
                {
                  run = "onlyoffice-desktopeditors %s";
                  orphan = true;
                  desc = "OnlyOffice";
                  for = "unix";
                }
              ];
            };
            open.prepend_rules = [
              {
                mime = "application/pdf";
                use = [
                  "pdf"
                  "browser"
                ];
              }
              {
                mime = "image/*";
                use = [
                  "image"
                  "annotate"
                  "browser"
                ];
              }
              {
                mime = "application/dicom";
                use = [ "image" ];
              }
              {
                url = "*.dcm";
                use = [ "image" ];
              }
              {
                mime = "{audio,video}/*";
                use = [ "play" ];
              }
              {
                url = "*.{csv,tsv,parquet,sqlite,db}";
                use = [
                  "visidata"
                  "edit"
                  "vscode"
                ];
              }
              {
                url = "*.{doc,docx,xls,xlsx,ppt,pptx,odt,ods,odp,rtf}";
                use = [ "office" ];
              }
              {
                mime = "application/json";
                use = [
                  "edit"
                  "visidata"
                  "vscode"
                ];
              }
              {
                mime = "text/*";
                use = [
                  "edit"
                  "vscode"
                ];
              }
            ];
          };
          keymap.mgr.prepend_keymap = [
            {
              on = "y";
              run = [
                "shell -- ${copyUri} %s"
                "yank"
              ];
              desc = "Yank & copy file URI to Wayland clipboard";
            }
            {
              on = "<C-n>";
              run = "shell --orphan -- ripdrag -A -x %s";
              desc = "Drag selected files (Wayland)";
            }
            {
              on = "<A-n>";
              run = "shell --orphan -- GDK_BACKEND=x11 ripdrag -A -x %s";
              desc = "Drag selected files (XWayland / OnlyOffice)";
            }
            {
              on = [
                "g"
                "w"
              ];
              run = "cd ~/workspace";
              desc = "Go to ~/workspace";
            }
            {
              on = [
                "g"
                "n"
              ];
              run = "cd ~/workspace/nixos";
              desc = "Go to ~/workspace/nixos";
            }
            {
              on = [
                "g"
                "D"
              ];
              run = "cd /home/data";
              desc = "Go to /home/data";
            }
            {
              on = [
                "g"
                "o"
              ];
              run = "cd ~/Documents";
              desc = "Go to ~/Documents";
            }
            {
              on = [
                "g"
                "p"
              ];
              run = "cd ~/Pictures";
              desc = "Go to ~/Pictures";
            }
          ];
        };
      };

      home.sessionVariables = {
        MANROFFOPT = "-c";
        MANPAGER = "sh -c 'col -bx | bat -l man -p'";
      };

      home.packages = with pkgs; [
        trash-cli
        swayimg
        ripdrag
        rsync
        aria2

        # Deterministic Nix, Lua & Shell formatters & linters
        nixfmt
        statix
        deadnix
        stylua
        shellcheck
        shfmt
        nix-search-tv

        # Hardware & GPU diagnostics
        pciutils
        usbutils
        nvtop

        # Yazi rich media previewers
        ffmpegthumbnailer
        poppler-utils
        imagemagick
        mediainfo
        exiftool
      ];
    };
}
