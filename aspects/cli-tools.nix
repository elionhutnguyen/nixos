# aspects/cli-tools.nix
# Aspect: Core CLI search, Yazi, Python/uv/SQL/VisiData, system monitor, Nix linters & hardware diagnostics
_: {
  den.aspects.cli-tools.homeManager =
    {
      lib,
      pkgs,
      ...
    }:
    let
      copyUri = pkgs.writeShellScript "yazi-copy-uri" ''
        [ "$#" -gt 0 ] || exit 0
        ${lib.getExe pkgs.python3} -c 'import pathlib, sys; sys.stdout.write("\r\n".join(pathlib.Path(p).absolute().as_uri() for p in sys.argv[1:]) + "\r\n")' "$@" \
          | ${lib.getExe' pkgs.wl-clipboard "wl-copy"} -t text/uri-list
      '';

      repoCheck = pkgs.writeShellApplication {
        name = "repo-check";
        runtimeInputs = with pkgs; [
          fd
          git
          gnugrep
          jq
          python3
          nixfmt
          statix
          deadnix
          ruff
          shellcheck
          shfmt
          stylua
          coreutils
        ];
        text = builtins.readFile ../scripts/repo-check.sh;
      };
    in
    {
      xdg.configFile = {
        "repomix/repomix.config.json".text = builtins.toJSON {
          output = {
            style = "markdown";
            parsableStyle = true;
            fileSummary = false;
            truncateBase64 = true;
            git.sortByChanges = true;
          };
          ignore = {
            useGitignore = true;
            useDotIgnore = true;
            useDefaultPatterns = true;
            customPatterns = [
              "**/.git/**"
              "**/.Trash-*/**"
              "**/.venv/**"
              "**/__pycache__/**"
              "**/*.pyc"
              "**/flake.lock"
              "**/uv.lock"
              "**/package-lock.json"
              "**/.env"
              "**/.env.*"
              "**/*.key"
              "**/*.pem"
              "**/result"
              "**/result-*"
              "**/GEMINI.md"
            ];
          };
          security = {
            enableSecurityCheck = true;
          };
        };
      };
      programs = {
        ripgrep.enable = true;
        fd.enable = true;
        btop.enable = true;
        bat.enable = true;
        fastfetch = {
          enable = true;
          settings = {
            logo.type = "small";
            display.separator = "  ";
            # RTD3-safe: omit vulkan/opengl/opencl so fastfetch never wakes the dGPU.
            modules = [
              "title"
              "separator"
              "os"
              "host"
              "kernel"
              "uptime"
              "packages"
              "shell"
              "wm"
              "terminal"
              "cpu"
              {
                type = "gpu";
                detectionMethod = "pci";
                driverSpecific = false;
                temp = false;
              }
              "memory"
              "disk"
              "battery"
              "break"
              "colors"
            ];
          };
        };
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
                  run = "brave-origin %s";
                  orphan = true;
                  desc = "Brave Origin";
                  for = "unix";
                }
              ];
              firefox = [
                {
                  run = "firefox %s";
                  orphan = true;
                  desc = "Firefox";
                  for = "unix";
                }
              ];
              markdown = [
                {
                  run = "glow -p %s";
                  block = true;
                  desc = "Glow (Markdown)";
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
                  run = "noctalia msg annotate %s1";
                  orphan = true;
                  desc = "Noctalia (Annotate)";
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
                  "firefox"
                ];
              }
              {
                mime = "image/*";
                use = [
                  "image"
                  "annotate"
                  "browser"
                  "firefox"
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
                url = "*.{html,htm}";
                use = [
                  "browser"
                  "firefox"
                  "edit"
                  "vscode"
                ];
              }
              {
                mime = "text/html";
                use = [
                  "browser"
                  "firefox"
                  "edit"
                  "vscode"
                ];
              }
              {
                url = "*.md";
                use = [
                  "edit"
                  "markdown"
                  "vscode"
                ];
              }
              {
                mime = "text/markdown";
                use = [
                  "edit"
                  "markdown"
                  "vscode"
                ];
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
                "c"
                "a"
              ];
              run = "shell -- ai pack %s";
              desc = "Pack selected file(s)/folder to Markdown & copy text for AI";
            }
            {
              on = [
                "c"
                "A"
              ];
              run = "shell -- ai pack -f %s";
              desc = "Pack selected file(s)/folder to .md & copy file URI for AI";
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
                "o"
              ];
              run = "cd ~/documents";
              desc = "Go to ~/documents";
            }
            {
              on = [
                "g"
                "d"
              ];
              run = "cd ~/downloads";
              desc = "Go to ~/downloads";
            }
            {
              on = [
                "g"
                "p"
              ];
              run = "cd ~/pictures";
              desc = "Go to ~/pictures";
            }
            {
              on = [
                "g"
                "v"
              ];
              run = "cd ~/videos";
              desc = "Go to ~/videos";
            }
            {
              on = [
                "g"
                "s"
              ];
              run = "cd ~/gdsync";
              desc = "Go to ~/gdsync";
            }
            {
              on = [
                "g"
                "g"
              ];
              run = "cd ~/games";
              desc = "Go to ~/games";
            }
            {
              on = [
                "g"
                "W"
              ];
              run = "cd ~/.local/share/waydroid/data/media/0";
              desc = "Go to Waydroid shared media";
            }
          ];
        };
      };

      home.sessionVariables = {
        MANROFFOPT = "-c";
        MANPAGER = "sh -c 'col -bx | bat -l man -p'";
        UV_PYTHON_PREFERENCE = "only-managed";
      };

      home.packages =
        with pkgs;
        [
          trash-cli
          swayimg
          glow
          ripdrag
          rsync
          repomix
          xh
          tokei
          age
          ripgrep-all
          scrcpy
          lan-mouse
          systemctl-tui
          posting
          gallery-dl

          # Deterministic Nix, Lua & Shell formatters & linters
          nixfmt
          statix
          deadnix
          stylua
          shellcheck
          shfmt
          nix-search-tv

          # Python, static analysis & SQL/data CLI tools
          python3
          basedpyright
          ruff
          uv
          sqlite
          duckdb
          visidata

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
        ]
        ++ [
          repoCheck
        ];
    };
}
