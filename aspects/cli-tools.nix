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
          Usage: aipack [-t|--text] [path...] [-- repomix-flags...]

          Pack directories or files via repomix into /tmp/ai-pack-*.md and copy the
          result to the Wayland clipboard.

          Options:
            -t, --text   Copy raw Markdown text instead of a file:// URI list
            -h, --help   Show this help message
            --           Forward remaining flags directly to repomix
          EOF
          }

          text_mode=0
          paths=()
          extra_flags=()
          while [[ $# -gt 0 ]]; do
            case "$1" in
              -t|--text)
                text_mode=1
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

          all_dirs=1
          for p in "''${paths[@]}"; do
            if [[ ! -e "$p" ]]; then
              printf 'aipack: path not found: %s\n' "$p" >&2
              exit 1
            fi
            if [[ ! -d "$p" ]]; then
              all_dirs=0
            fi
          done

          ts=$(date +%Y%m%d-%H%M%S)
          if [[ "$all_dirs" -eq 1 ]]; then
            if [[ ''${#paths[@]} -eq 1 ]]; then
              raw_dir=$(basename -- "$(realpath -- "''${paths[0]}")")
              safe_dir=$(printf '%s' "$raw_dir" | tr -cs 'A-Za-z0-9._-' '-')
              safe_dir="''${safe_dir#-}"
              safe_dir="''${safe_dir%-}"
              : "''${safe_dir:=dir}"
              out="/tmp/ai-pack-''${safe_dir}-''${ts}.md"
            else
              out="/tmp/ai-pack-multi-''${ts}.md"
            fi
            repomix --output "$out" "''${extra_flags[@]}" "''${paths[@]}"
          else
            out="/tmp/ai-pack-files-''${ts}.md"
            {
              for p in "''${paths[@]}"; do
                if [[ -d "$p" ]]; then
                  fd --hidden --type f --absolute-path . "$p"
                else
                  realpath -- "$p"
                fi
              done
            } | repomix --stdin --output "$out" "''${extra_flags[@]}"
          fi

          if [[ "$text_mode" -eq 1 ]]; then
            wl-copy < "$out" >/dev/null 2>&1
            printf 'Packed -> %s (raw Markdown text)\n' "$out"
          else
            python3 -c 'import pathlib, sys; sys.stdout.write(pathlib.Path(sys.argv[1]).resolve().as_uri() + "\r\n")' "$out" \
              | wl-copy -t text/uri-list >/dev/null 2>&1
            printf 'Packed -> %s (file URI: text/uri-list)\n' "$out"
          fi
        '';
      };

      aisysScript = pkgs.writeText "aisys.py" ''
        import argparse
        import pathlib
        import re
        import sys


        def parse_frontmatter(text, fallback_name):
            m = re.match(r"^---\r?\n(.*?)\r?\n---\r?\n?", text, re.DOTALL)
            if not m:
                return fallback_name, "", text.strip()
            fm = m.group(1)
            body = text[m.end() :].strip()
            name = fallback_name
            desc = ""
            for line in fm.splitlines():
                if ":" not in line:
                    continue
                k, v = line.split(":", 1)
                k = k.strip()
                v = v.strip().strip("'\"")
                if k == "name" and v:
                    name = v
                elif k == "description" and v:
                    desc = v
            return name, desc, body


        def main():
            parser = argparse.ArgumentParser(prog="aisys")
            parser.add_argument("dir", help="Directory containing GEMINI.md and skills/")
            parser.add_argument(
                "-a",
                "--append",
                action="append",
                default=[],
                dest="appends",
                help="Extra Markdown file to append as a separated section",
            )
            args = parser.parse_args()

            root = pathlib.Path(args.dir).expanduser().resolve()
            if not root.is_dir():
                print(f"aisys: directory not found: {root}", file=sys.stderr)
                sys.exit(1)

            gemini_path = root / "GEMINI.md"
            if not gemini_path.is_file():
                print(f"aisys: missing GEMINI.md in {root}", file=sys.stderr)
                sys.exit(1)

            extra_paths = []
            for raw_extra in args.appends:
                p = pathlib.Path(raw_extra).expanduser().resolve()
                if not p.is_file():
                    print(f"aisys: append file not found: {p}", file=sys.stderr)
                    sys.exit(1)
                extra_paths.append(p)

            sections = [gemini_path.read_text(encoding="utf-8").strip()]
            skill_names = []
            skills_dir = root / "skills"
            if skills_dir.is_dir():
                for skill_file in sorted(skills_dir.glob("*/SKILL.md")):
                    raw = skill_file.read_text(encoding="utf-8")
                    name, desc, body = parse_frontmatter(raw, skill_file.parent.name)
                    skill_names.append(name)
                    header = (
                        f"> **Skill `{name}`** — _When to use:_ {desc}"
                        if desc
                        else f"> **Skill `{name}`**"
                    )
                    sections.append(f"{header}\n\n{body}" if body else header)

            extra_names = []
            for p in extra_paths:
                content = p.read_text(encoding="utf-8").strip()
                if content:
                    sections.append(content)
                label = (
                    f"{p.parent.name}/{p.name}"
                    if p.name == "GEMINI.md" and p.parent.name
                    else p.name
                )
                extra_names.append(label)

            compiled = "\n\n---\n\n".join(s for s in sections if s) + "\n"
            sys.stdout.write(compiled)

            size_bytes = len(compiled.encode("utf-8"))
            size_kb = size_bytes / 1024
            tokens = max(1, round(size_bytes / 4))
            names_disp = ", ".join(skill_names) if skill_names else "none"
            extra_summary = (
                f" + {len(extra_names)} extra ({', '.join(extra_names)})"
                if extra_names
                else ""
            )
            print(
                f"aisys: GEMINI.md + {len(skill_names)} skills ({names_disp}){extra_summary} — {size_kb:.1f} KB (~{tokens} tokens)",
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
          Usage: aisys [-p|--print] [-a|--append <file>]... [dir]

          Compile GEMINI.md and skills/*/SKILL.md into plain system-prompt Markdown
          and copy to the Wayland clipboard (or print to stdout with -p).

          Options:
            -p, --print          Print compiled Markdown to stdout without touching clipboard
            -a, --append <file>  Append extra Markdown file as a separated section (repeatable)
            -h, --help           Show this help message
          EOF
          }

          print_mode=0
          append_args=()
          dirs=()
          while [[ $# -gt 0 ]]; do
            case "$1" in
              -p|--print)
                print_mode=1
                shift
                ;;
              -a|--append)
                if [[ $# -lt 2 || -z "$2" ]]; then
                  printf 'aisys: %s requires a file argument\n' "$1" >&2
                  usage >&2
                  exit 1
                fi
                append_args+=(-a "$2")
                shift 2
                ;;
              --append=*)
                val="''${1#*=}"
                if [[ -z "$val" ]]; then
                  printf 'aisys: --append requires a file argument\n' >&2
                  usage >&2
                  exit 1
                fi
                append_args+=(-a "$val")
                shift
                ;;
              -h|--help)
                usage
                exit 0
                ;;
              --)
                shift
                dirs+=("$@")
                break
                ;;
              -*)
                printf 'aisys: unknown option: %s\n' "$1" >&2
                usage >&2
                exit 1
                ;;
              *)
                dirs+=("$1")
                shift
                ;;
            esac
          done

          if [[ ''${#dirs[@]} -gt 1 ]]; then
            printf 'aisys: expected at most 1 directory argument\n' >&2
            usage >&2
            exit 1
          fi

          dir="''${dirs[0]:-''${AISYS_DIR:-$HOME/workspace/ai-instructions}}"
          if [[ "$print_mode" -eq 1 ]]; then
            exec python3 ${aisysScript} "''${append_args[@]}" -- "$dir"
          fi

          compiled=$(python3 ${aisysScript} "''${append_args[@]}" -- "$dir")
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
              on = "P";
              run = "shell -- aipack %s";
              desc = "Pack selected file(s)/folder to .md & copy URI for AI";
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
