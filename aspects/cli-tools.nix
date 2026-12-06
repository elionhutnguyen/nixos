# aspects/cli-tools.nix
# Aspect: Core CLI search, Yazi file manager, system monitor, Nix linters & hardware diagnostics
_: {
  den.aspects.cli-tools.homeManager =
    {
      config,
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

      aipack = pkgs.writeShellApplication {
        name = "aipack";
        runtimeInputs = [
          pkgs.repomix
          pkgs.fd
          pkgs.python3
          pkgs.wl-clipboard
          pkgs.coreutils
        ];
        text = ''
          usage() {
            cat <<'EOF'
          Usage: aipack [-f|--file] [path...] [-- repomix-flags...]

          Pack directories or files via repomix into /tmp/ai-pack-*.md and copy raw
          Markdown text to the Wayland clipboard by default.

          Options:
            -f, --file   Copy a file:// URI list (text/uri-list) instead of raw Markdown text
            -h, --help   Show this help message
            --           Forward remaining flags directly to repomix
          EOF
          }

          file_uri_mode=0
          paths=()
          extra_flags=()
          while [[ $# -gt 0 ]]; do
            case "$1" in
              -f|--file)
                file_uri_mode=1
                shift
                ;;
              -h|--help)
                usage
                exit 0
                ;;
              --)
                shift
                extra_flags+=("$@")
                break
                ;;
              -*)
                printf 'aipack: unknown option: %s\n' "$1" >&2
                usage >&2
                exit 1
                ;;
              *)
                paths+=("$1")
                shift
                ;;
            esac
          done

          if [[ ''${#paths[@]} -eq 0 ]]; then
            paths=(".")
          fi

          for p in "''${paths[@]}"; do
            if [[ ! -e "$p" ]]; then
              printf 'aipack: path not found: %s\n' "$p" >&2
              exit 1
            fi
          done

          ts=$(date +%Y%m%d-%H%M%S)
          if [[ ''${#paths[@]} -eq 1 && -d "''${paths[0]}" ]]; then
            raw_dir=$(basename -- "$(realpath -- "''${paths[0]}")")
            safe_dir=$(printf '%s' "$raw_dir" | tr -cs 'A-Za-z0-9._-' '-')
            safe_dir="''${safe_dir#-}"
            safe_dir="''${safe_dir%-}"
            : "''${safe_dir:=dir}"
            out="/tmp/ai-pack-''${safe_dir}-''${ts}.md"
          else
            out="/tmp/ai-pack-multi-''${ts}.md"
          fi

          {
            for p in "''${paths[@]}"; do
              if [[ -d "$p" ]]; then
                fd --hidden --exclude .git --type f --absolute-path . "$p"
              else
                realpath -- "$p"
              fi
            done
          } | sort -u | repomix --stdin --output "$out" "''${extra_flags[@]}"

          if [[ "$file_uri_mode" -eq 1 ]]; then
            python3 -c 'import pathlib, sys; sys.stdout.write(pathlib.Path(sys.argv[1]).resolve().as_uri() + "\r\n")' "$out" \
              | wl-copy -t text/uri-list >/dev/null 2>&1
            printf 'Packed -> %s (file URI: text/uri-list)\n' "$out"
          else
            wl-copy < "$out" >/dev/null 2>&1
            printf 'Packed -> %s (raw Markdown text)\n' "$out"
          fi
        '';
      };

      aisysScript = pkgs.writeText "aisys.py" ''
        import argparse
        import pathlib
        import sys


        def resolve_target(target, global_path):
            if target == "global":
                if not global_path.is_file():
                    print(f"aisys: global file not found: {global_path}", file=sys.stderr)
                    sys.exit(1)
                return global_path
            p = pathlib.Path(target).expanduser()
            if p.is_file():
                return p.resolve()
            if p.is_dir():
                candidate = p / "GEMINI.md"
                if candidate.is_file():
                    return candidate.resolve()
            if target not in (".", "..") and not p.is_absolute() and not target.startswith("~"):
                ws_candidate = pathlib.Path.home() / "workspace" / target / "GEMINI.md"
                if ws_candidate.is_file():
                    return ws_candidate.resolve()
            print(
                f"aisys: target not found: {target} (expected 'global', file, dir with GEMINI.md, or ~/workspace/{target}/GEMINI.md)",
                file=sys.stderr,
            )
            sys.exit(1)


        def main():
            parser = argparse.ArgumentParser(prog="aisys")
            parser.add_argument("--global", dest="global_file", required=True, help="Path to Global GEMINI.md")
            parser.add_argument(
                "targets",
                nargs="*",
                help="Targets to combine in order ('global', project name, dir, or file; defaults to 'global')",
            )
            args = parser.parse_args()

            global_path = pathlib.Path(args.global_file).expanduser().resolve()
            targets = args.targets or ["global"]

            resolved = []
            seen = set()
            for target in targets:
                p = resolve_target(target, global_path)
                if p not in seen:
                    seen.add(p)
                    resolved.append(p)

            sections = []
            labels = []
            for p in resolved:
                content = p.read_text(encoding="utf-8").strip()
                if content:
                    sections.append(content)
                if p == global_path:
                    label = "global"
                elif p.name == "GEMINI.md" and p.parent.name:
                    label = f"{p.parent.name}/{p.name}"
                else:
                    label = p.name
                labels.append(label)

            compiled = "\n\n---\n\n".join(sections) + ("\n" if sections else "")
            sys.stdout.write(compiled)

            size_bytes = len(compiled.encode("utf-8"))
            size_kb = size_bytes / 1024
            tokens = max(1, round(size_bytes / 4))
            summary = " + ".join(labels)
            print(
                f"aisys: {summary} — {size_kb:.1f} KB (~{tokens} tokens)",
                file=sys.stderr,
            )


        if __name__ == "__main__":
            main()
      '';

      aisys = pkgs.writeShellApplication {
        name = "aisys";
        runtimeInputs = [
          pkgs.python3
          pkgs.wl-clipboard
        ];
        text = ''
          usage() {
            cat <<'EOF'
          Usage: aisys [-p|--print] [global|project|dir|file]...

          Combine selected GEMINI.md / Markdown files (default: global) in order into
          plain system-prompt Markdown and copy to the Wayland clipboard (or print with -p).

          Options:
            -p, --print   Print compiled Markdown to stdout without touching clipboard
            -h, --help    Show this help message
          EOF
          }

          print_mode=0
          targets=()
          while [[ $# -gt 0 ]]; do
            case "$1" in
              -p|--print)
                print_mode=1
                shift
                ;;
              -h|--help)
                usage
                exit 0
                ;;
              --)
                shift
                targets+=("$@")
                break
                ;;
              -*)
                printf 'aisys: unknown option: %s\n' "$1" >&2
                usage >&2
                exit 1
                ;;
              *)
                targets+=("$1")
                shift
                ;;
            esac
          done

          global_file="''${AISYS_GLOBAL:-$HOME/workspace/nixos/config/gemini/GEMINI.md}"
          if [[ "$print_mode" -eq 1 ]]; then
            exec python3 ${aisysScript} --global "$global_file" -- "''${targets[@]}"
          fi

          compiled=$(python3 ${aisysScript} --global "$global_file" -- "''${targets[@]}")
          printf '%s\n' "$compiled" | wl-copy >/dev/null 2>&1
        '';
      };

      keys = pkgs.writeShellApplication {
        name = "keys";
        runtimeInputs = [
          pkgs.python3
          pkgs.fzf
          pkgs.wl-clipboard
          pkgs.coreutils
        ];
        text = ''
          usage() {
            cat <<'EOF'
          Usage: keys [--export-docs [dir]]

          Open the interactive fzf cheatsheet across TOML catalogs and live configs.

          Options:
            --export-docs [dir]  Export Markdown docs (default: ~/workspace/nixos/docs)
            -h, --help           Show this help message
          EOF
          }

          case "''${1:-}" in
            "")
              ;;
            -h|--help)
              usage
              exit 0
              ;;
            --export-docs)
              shift
              exec python3 ${../scripts/keys.py} --export-docs "$@"
              ;;
            *)
              printf 'keys: unknown option: %s\n' "$1" >&2
              usage >&2
              exit 1
              ;;
          esac

          out=$(
            python3 ${../scripts/keys.py} | fzf \
              --ansi \
              --delimiter=$'\t' \
              --with-nth=1 \
              --layout=reverse \
              --border=rounded \
              --height=100% \
              --prompt="Cheatsheet > " \
              --header="Search commands & keybinds (e.g. [Nix] [Git] [Python] [Data] [Files] [Custom] [Tools] [Niri])  |  Enter: copy cmd  |  Ctrl+Y: copy example  |  Esc: close" \
              --preview-window='down,30%,wrap,border-top' \
              --preview='printf "\033[1;36m[%s]\033[0m  \033[1m%s\033[0m\n\n\033[1;33mWhat:\033[0m    %s\n\033[1;32mExample:\033[0m %s\n\033[1;35mTip:\033[0m     %s\n" {5} {2} {6} {3} {4}' \
              --expect=ctrl-y
          ) || true
          if [[ -n "$out" ]]; then
            {
              IFS= read -r key || true
              IFS= read -r selected || true
            } <<< "$out"
            if [[ -n "$selected" ]]; then
              if [[ "$key" == "ctrl-y" ]]; then
                val=$(printf '%s\n' "$selected" | cut -f3)
              else
                val=$(printf '%s\n' "$selected" | cut -f2)
              fi
              if [[ -n "$val" ]]; then
                printf '%s' "$val" | wl-copy >/dev/null 2>&1
              fi
            fi
          fi
        '';
      };
    in
    {
      xdg.configFile = {
        "cheatsheet".source =
          config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/workspace/nixos/config/cheatsheet";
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
              run = "shell -- aipack %s";
              desc = "Pack selected file(s)/folder to Markdown & copy text for AI";
            }
            {
              on = [
                "c"
                "A"
              ];
              run = "shell -- aipack -f %s";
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
      };

      home.packages =
        with pkgs;
        [
          trash-cli
          swayimg
          glow
          ripdrag
          rsync
          aria2
          repomix
          xh
          tokei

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
        ]
        ++ [
          aipack
          aisys
          keys
        ];
    };
}
