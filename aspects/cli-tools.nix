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

      aipackConcat = pkgs.writeText "aipack-concat.py" ''
        import pathlib
        import re
        import sys

        LANG_MAP = {
            ".nix": "nix",
            ".py": "python",
            ".lua": "lua",
            ".sh": "bash",
            ".bash": "bash",
            ".zsh": "bash",
            ".kdl": "kdl",
            ".json": "json",
            ".yaml": "yaml",
            ".yml": "yaml",
            ".toml": "toml",
            ".sql": "sql",
            ".md": "markdown",
            ".ts": "typescript",
            ".tsx": "tsx",
            ".js": "javascript",
            ".jsx": "jsx",
            ".rs": "rust",
            ".go": "go",
            ".c": "c",
            ".h": "c",
            ".cpp": "cpp",
            ".hpp": "cpp",
            ".typ": "typst",
            ".tex": "latex",
            ".csv": "csv",
            ".html": "html",
            ".css": "css",
            ".r": "r",
        }
        SKIP_DIRS = {".git"}
        SKIP_FILES = {"flake.lock", "uv.lock", "package-lock.json"}

        def collect_files(inputs):
            cwd = pathlib.Path.cwd().resolve()
            entries = []
            seen = set()

            def add_file(file_path, label):
                real = file_path.resolve()
                if real in seen or not real.is_file():
                    return
                seen.add(real)
                entries.append((real, label))

            for raw in inputs:
                p = pathlib.Path(raw)
                if p.is_dir():
                    base = p.name or str(p)
                    for child in sorted(p.rglob("*")):
                        if any(part in SKIP_DIRS for part in child.parts):
                            continue
                        if child.is_file() and child.name not in SKIP_FILES:
                            rel = child.relative_to(p)
                            add_file(child, f"{base}/{rel}")
                elif p.is_file():
                    real = p.resolve()
                    try:
                        label = str(real.relative_to(cwd))
                    except ValueError:
                        label = p.name
                    add_file(p, label)
            return entries

        def main():
            out_path = pathlib.Path(sys.argv[1])
            entries = collect_files(sys.argv[2:])
            chunks = []
            for file_path, label in entries:
                raw = file_path.read_bytes()
                if b"\x00" in raw:
                    chunks.append(f"## File: {label}\n\n_Binary file skipped._\n")
                    continue
                text = raw.decode("utf-8", errors="replace")
                lang = LANG_MAP.get(file_path.suffix.lower(), "")
                max_ticks = max((len(m.group(0)) for m in re.finditer(r"`+", text)), default=0)
                fence = "`" * max(3, max_ticks + 1)
                body = text if text.endswith("\n") else text + "\n"
                chunks.append(f"## File: {label}\n\n{fence}{lang}\n{body}{fence}\n")
            out_path.write_text("\n".join(chunks), encoding="utf-8")

        if __name__ == "__main__":
            main()
      '';

      aipack = pkgs.writeShellApplication {
        name = "aipack";
        runtimeInputs = [
          pkgs.repomix
          pkgs.python3
          pkgs.wl-clipboard
          pkgs.coreutils
        ];
        text = ''
          usage() {
            cat <<'EOF'
          Usage: aipack [-t|--text] [path...]

          Pack a directory (via repomix) or 1+ files into /tmp/ai-pack-*.md and
          copy the result to the Wayland clipboard.

          Options:
            -t, --text   Copy raw Markdown text instead of a file:// URI list
            -h, --help   Show this help message
          EOF
          }

          text_mode=0
          paths=()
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
                paths+=("$@")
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
            repomix --style markdown --ignore "**/flake.lock,**/uv.lock,**/package-lock.json" --output "$out" "''${paths[0]}"
          else
            out="/tmp/ai-pack-files-''${ts}.md"
            python3 ${aipackConcat} "$out" "''${paths[@]}"
          fi

          if [[ "$text_mode" -eq 1 ]]; then
            wl-copy < "$out"
            printf 'Packed -> %s (raw Markdown text)\n' "$out"
          else
            python3 -c 'import pathlib, sys; sys.stdout.write(pathlib.Path(sys.argv[1]).resolve().as_uri() + "\r\n")' "$out" \
              | wl-copy -t text/uri-list
            printf 'Packed -> %s (file URI: text/uri-list)\n' "$out"
          fi
        '';
      };

      aisysScript = pkgs.writeText "aisys.py" ''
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
            if len(sys.argv) != 2:
                print("aisys: expected 1 directory argument", file=sys.stderr)
                sys.exit(1)

            root = pathlib.Path(sys.argv[1]).expanduser().resolve()
            if not root.is_dir():
                print(f"aisys: directory not found: {root}", file=sys.stderr)
                sys.exit(1)

            gemini_path = root / "GEMINI.md"
            if not gemini_path.is_file():
                print(f"aisys: missing GEMINI.md in {root}", file=sys.stderr)
                sys.exit(1)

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

            compiled = "\n\n---\n\n".join(s for s in sections if s) + "\n"
            sys.stdout.write(compiled)

            size_bytes = len(compiled.encode("utf-8"))
            size_kb = size_bytes / 1024
            tokens = max(1, round(size_bytes / 4))
            names_disp = ", ".join(skill_names) if skill_names else "none"
            print(
                f"aisys: GEMINI.md + {len(skill_names)} skills ({names_disp}) — {size_kb:.1f} KB (~{tokens} tokens)",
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
          Usage: aisys [-p|--print] [dir]

          Compile GEMINI.md and skills/*/SKILL.md into plain system-prompt Markdown
          and copy to the Wayland clipboard (or print to stdout with -p).

          Options:
            -p, --print  Print compiled Markdown to stdout without touching clipboard
            -h, --help   Show this help message
          EOF
          }

          print_mode=0
          dirs=()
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
            exec python3 ${aisysScript} "$dir"
          fi

          compiled=$(python3 ${aisysScript} "$dir")
          printf '%s\n' "$compiled" | wl-copy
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

          selected=$(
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
              --bind='ctrl-y:execute-silent(printf "%s" {3} | wl-copy)+abort'
          ) || true
          if [[ -n "$selected" ]]; then
            cmd=$(printf '%s\n' "$selected" | cut -f2)
            if [[ -n "$cmd" ]]; then
              printf '%s' "$cmd" | wl-copy
            fi
          fi
        '';
      };
    in
    {
      xdg.configFile."cheatsheet".source =
        config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/workspace/nixos/config/cheatsheet";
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
