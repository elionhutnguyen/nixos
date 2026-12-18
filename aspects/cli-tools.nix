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
          Usage: keys [-h|--help]

          Open the interactive fzf cheatsheet across TOML catalogs and live configs.

          Options:
            -h, --help  Show this help message
          EOF
          }

          case "''${1:-}" in
            "")
              ;;
            -h|--help)
              usage
              exit 0
              ;;
            *)
              printf 'keys: unknown option: %s\n' "$1" >&2
              usage >&2
              exit 1
              ;;
          esac

          cache_dir="''${XDG_CACHE_HOME:-$HOME/.cache}/keys"
          cache_file="$cache_dir/entries.tsv"
          repo="$HOME/workspace/nixos"

          needs_refresh=0
          if [[ ! -s "$cache_file" ]]; then
            needs_refresh=1
          else
            for src in \
              "$repo/config/cheatsheet" \
              "$repo"/config/cheatsheet/*.toml \
              "$repo/config/umbriel/config.toml" \
              "$repo/config/nvim/init.lua" \
              "$repo/aspects/cli-tools.nix" \
              "$repo/aspects/zsh.nix" \
              "$repo/scripts/keys.py" \
              ${../scripts/keys.py}; do
              if [[ -e "$src" && "$src" -nt "$cache_file" ]]; then
                needs_refresh=1
                break
              fi
            done
          fi

          if (( needs_refresh )); then
            mkdir -p "$cache_dir"
            tmp=$(mktemp "$cache_dir/entries.tsv.XXXXXX")
            if python3 ${../scripts/keys.py} > "$tmp"; then
              mv -f "$tmp" "$cache_file"
            else
              rm -f -- "$tmp"
              exit 1
            fi
          fi

          out=$(
            fzf \
              --ansi \
              --delimiter=$'\t' \
              --with-nth=1 \
              --layout=reverse \
              --border=rounded \
              --height=100% \
              --prompt="Cheatsheet > " \
              --header="Search commands & keybinds (e.g. [Nix] [Git] [Files] [Custom] [Umbriel] [Neovim] [Yazi] [Zsh])  |  Enter: copy cmd  |  Ctrl+Y: copy example  |  Esc: close" \
              --preview-window='down,30%,wrap,border-top' \
              --preview='printf "\033[1;36m[%s]\033[0m  \033[1m%s\033[0m\n\n\033[1;33mWhat:\033[0m    %s\n\033[1;32mExample:\033[0m %s\n\033[1;35mTip:\033[0m     %s\n" {5} {2} {6} {3} {4}' \
              --expect=ctrl-y < "$cache_file"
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

      repoCheck = pkgs.writeShellApplication {
        name = "repo-check";
        runtimeInputs = with pkgs; [
          fd
          git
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
        text = ''
          export PYTHONDONTWRITEBYTECODE=1

          usage() {
            cat <<'EOF'
          Usage: repo-check [-f|--fix] [-a|--full] [repo-dir] [-h|--help]

          Zero-pollution formatter, linter, and offline flake evaluator for the NixOS repo.

          Options:
            -f, --fix   Auto-format Nix, shell, Python, and Lua/Luau files before checking
            -a, --full  Also run offline read-only nix eval across all nixosConfigurations
            -h, --help  Show this help message
          EOF
          }

          fix_mode=0
          full_mode=0
          repo_arg=""

          while (( $# > 0 )); do
            case "$1" in
              -h|--help)
                usage
                exit 0
                ;;
              -f|--fix)
                fix_mode=1
                shift
                ;;
              -a|--full)
                full_mode=1
                shift
                ;;
              -*)
                printf 'repo-check: unknown option: %s\n' "$1" >&2
                usage >&2
                exit 1
                ;;
              *)
                if [[ -n "$repo_arg" ]]; then
                  printf 'repo-check: unexpected extra argument: %s\n' "$1" >&2
                  usage >&2
                  exit 1
                fi
                repo_arg="$1"
                shift
                ;;
            esac
          done

          if [[ -n "$repo_arg" ]]; then
            cd "$repo_arg"
          fi

          if ! repo_root=$(git rev-parse --show-toplevel 2>/dev/null); then
            printf 'repo-check: not inside a git repository.\n' >&2
            exit 1
          fi
          cd "$repo_root"

          failed=0
          run_step() {
            local label="$1"
            shift
            printf '==> %s\n' "$label"
            if ! "$@"; then
              failed=1
            fi
          }

          if (( fix_mode )); then
            run_step "nixfmt" fd -e nix -X nixfmt
            run_step "shfmt -w" shfmt -w scripts/*.sh
            run_step "ruff format" ruff format --no-cache scripts/
            run_step "stylua" stylua config/nvim/init.lua config/wezterm/wezterm.lua config/noctalia/plugins/*.luau
          fi

          run_step "nixfmt --check" fd -e nix -X nixfmt --check
          run_step "statix check ." statix check .
          run_step "deadnix ." deadnix .
          run_step "ruff check" ruff check --no-cache scripts/
          run_step "ruff format --check" ruff format --check --no-cache scripts/
          run_step "shellcheck" shellcheck scripts/*.sh
          run_step "shfmt -d" shfmt -d scripts/*.sh
          run_step "stylua --check" stylua --check config/nvim/init.lua config/wezterm/wezterm.lua config/noctalia/plugins/*.luau
          run_step "toml validate" fd -e toml config -X python3 -B -c 'import pathlib, sys, tomllib; [tomllib.loads(pathlib.Path(p).read_text(encoding="utf-8")) for p in sys.argv[1:]]'
          run_step "keys.py parse" python3 -B -c 'import sys; sys.path.insert(0, "scripts"); import keys; rows = keys.collect_rows(); assert len(rows) > 0, "no rows collected"'
          if command -v umbriel >/dev/null 2>&1; then
            run_step "umbriel config validate" umbriel config validate
          fi

          if (( failed )); then
            printf 'repo-check: one or more checks failed.\n' >&2
            exit 1
          fi

          if (( full_mode )); then
            untracked_nix=$(git status --porcelain -- '*.nix' | grep '^?? ' || true)
            if [[ -n "$untracked_nix" ]]; then
              printf 'repo-check: warning: untracked .nix files (skipped by flakes until git add):\n%s\n' "$untracked_nix" >&2
            fi

            printf '==> nix eval (hosts)\n'
            if ! mapfile -t hosts < <(
              nix eval --offline --no-write-lock-file --no-update-lock-file --no-allow-import-from-derivation --read-only \
                --json .#nixosConfigurations --apply builtins.attrNames | jq -r '.[]'
            ); then
              printf 'repo-check: failed to list nixosConfigurations.\n' >&2
              exit 1
            fi

            for host in "''${hosts[@]}"; do
              run_step "nix eval ($host)" \
                nix eval --offline --no-write-lock-file --no-update-lock-file --no-allow-import-from-derivation --read-only \
                --raw ".#nixosConfigurations.$host.config.system.build.toplevel.name"
              printf '\n'
            done

            if (( failed )); then
              printf 'repo-check: one or more host evaluations failed.\n' >&2
              exit 1
            fi
          fi

          printf 'repo-check: all checks passed.\n'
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
                "c"
                "c"
              ];
              run = "shell -- ai check add %s";
              desc = "Stage selected file(s)/folder for ai check";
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
          keys
          repoCheck
        ];
    };
}
