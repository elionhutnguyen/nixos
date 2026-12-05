# aspects/zsh.nix
# Aspect: Multi-class Zsh shell (system registration, login shell & HM fzf-tab/Zoxide/Starship)
{ inputs, ... }:
{
  den.aspects.zsh = {
    nixos = {
      programs.zsh.enable = true;
      environment.pathsToLink = [ "/share/zsh" ];
    };

    user =
      { pkgs, ... }:
      {
        shell = pkgs.zsh;
      };

    homeManager =
      {
        config,
        lib,
        pkgs,
        ...
      }:
      let
        wlCopy = lib.getExe' pkgs.wl-clipboard "wl-copy";
      in
      {
        imports = [ inputs.nix-index-database.homeModules.default ];

        programs = {
          tmux = {
            enable = true;
            terminal = "tmux-256color";
            keyMode = "vi";
            baseIndex = 1;
            escapeTime = 0;
            historyLimit = 50000;
            mouse = true;
            focusEvents = true;
            customPaneNavigationAndResize = true;
            plugins = [
              {
                plugin = pkgs.tmuxPlugins.extrakto;
                extraConfig = ''
                  set -g @extrakto_clip_tool "${wlCopy}"
                '';
              }
            ];
            extraConfig = ''
              # Ghostty truecolor & passthrough (keeps Yazi image previews working inside tmux)
              set -as terminal-features ",xterm-ghostty:RGB"
              set -g allow-passthrough on
              set -g set-clipboard on
              set -g renumber-windows on

              # Vi copy-mode yanking straight to Wayland clipboard
              bind -T copy-mode-vi v send-keys -X begin-selection
              bind -T copy-mode-vi C-v send-keys -X rectangle-toggle
              bind -T copy-mode-vi y send-keys -X copy-pipe-and-cancel "${wlCopy}"

              # Splits and new windows inherit current directory
              bind | split-window -h -c "#{pane_current_path}"
              bind - split-window -v -c "#{pane_current_path}"
              bind c new-window -c "#{pane_current_path}"
            '';
          };

          zsh = {
            enable = true;
            dotDir = "${config.xdg.configHome}/zsh";
            defaultKeymap = "emacs";

            shellAliases = {
              ns = "nix-search-tv print | fzf --preview 'nix-search-tv preview {}' --scheme history";
              tm = "tmux new-session -A -s main";
              lg = "lazygit";
              cs = "keys";
            };

            autosuggestion = {
              enable = true;
              strategy = [
                "history"
                "completion"
              ];
            };

            fastSyntaxHighlighting.enable = true;

            history = {
              path = "${config.xdg.stateHome}/zsh/history";
              size = 100000;
              save = 100000;
              extended = true;
              expireDuplicatesFirst = true;
              ignoreAllDups = true;
            };

            setOptions = [
              "AUTO_CD"
              "HIST_FCNTL_LOCK"
              "HIST_VERIFY"
              "INTERACTIVE_COMMENTS"
            ];

            initContent = lib.mkMerge [
              (lib.mkOrder 600 ''
                source ${pkgs.zsh-fzf-tab}/share/fzf-tab/fzf-tab.plugin.zsh

                zstyle ':completion:*' matcher-list 'm:{a-z}={A-Za-z}'
                zstyle ':completion:*' list-colors "''${(s.:.)LS_COLORS}"
                zstyle ':completion:*' menu no
                zstyle ':completion:*:descriptions' format '[%d]'
                zstyle ':fzf-tab:*' switch-group '<' '>'
                zstyle ':fzf-tab:complete:cd:*' fzf-preview '${lib.getExe' pkgs.coreutils "ls"} -1 --color=always $realpath'
              '')

              (lib.mkOrder 1000 ''
                bindkey '^[[1;5C' forward-word
                bindkey '^[[1;5D' backward-word
                bindkey '^[[3~'   delete-char
                bindkey '^[[H'    beginning-of-line
                bindkey '^[[F'    end-of-line

                # Edit command line in $EDITOR (Ctrl+x Ctrl+e)
                autoload -Uz edit-command-line
                zle -N edit-command-line
                bindkey '^X^E' edit-command-line

                # Copy current command line to Wayland clipboard (Ctrl+x y)
                copy-command-line() {
                  if [[ -n "$BUFFER" ]]; then
                    printf '%s' "$BUFFER" | ${wlCopy}
                    zle -M "Copied command line to clipboard"
                  fi
                }
                zle -N copy-command-line
                bindkey '^Xy' copy-command-line

                # Prefix-filtered history search on Up/Down arrows (CSI & SS3 for Ghostty & tmux)
                autoload -Uz up-line-or-beginning-search down-line-or-beginning-search
                zle -N up-line-or-beginning-search
                zle -N down-line-or-beginning-search
                bindkey '^[[A' up-line-or-beginning-search
                bindkey '^[OA' up-line-or-beginning-search
                bindkey '^[[B' down-line-or-beginning-search
                bindkey '^[OB' down-line-or-beginning-search

                dl() {
                  if (( $# == 0 )); then
                    print -u2 "Usage: dl <url> [aria2c-args...]"
                    return 1
                  fi
                  aria2c -c -x 16 -s 16 -k 1M --file-allocation=falloc "$@"
                }

                gpatch() {
                  local -a rsync_opts=(
                    -av
                    --checksum
                    --exclude='.git/'
                    --exclude='.gitignore'
                    --exclude='.gitattributes'
                    --exclude='README*'
                    --exclude='LICENSE*'
                    --exclude='save/'
                    --exclude='saves/'
                    --exclude='www/save/'
                    --exclude='game/saves/'
                  )

                  if [[ "''${1:-}" == "--dry" || "''${1:-}" == "-n" ]]; then
                    rsync_opts+=(--dry-run)
                    shift
                  fi

                  if (( $# != 2 )); then
                    print -u2 "Usage: gpatch [--dry|-n] <patch-dir> <game-dir>"
                    return 1
                  fi

                  local patch_dir="$1"
                  local game_dir="$2"

                  if [[ ! -d "$patch_dir" ]]; then
                    print -u2 "gpatch: patch directory not found: $patch_dir"
                    return 1
                  fi

                  if [[ ! -d "$game_dir" ]]; then
                    print -u2 "gpatch: game directory not found: $game_dir"
                    return 1
                  fi

                  local repo_root
                  if ! repo_root=$(git -C "$patch_dir" rev-parse --show-toplevel 2>/dev/null); then
                    print -u2 "gpatch: not inside a Git repository: $patch_dir"
                    return 1
                  fi

                  git -C "$repo_root" pull --ff-only || return 1

                  rsync "''${rsync_opts[@]}" "''${patch_dir%/}/" "''${game_dir%/}/"
                }

                gcm() {
                  local auto_yes=0
                  while (( $# > 0 )); do
                    case "$1" in
                      -y|--yes)
                        auto_yes=1
                        shift
                        ;;
                      -h|--help)
                        print "Usage: gcm [-y|--yes]"
                        return 0
                        ;;
                      *)
                        print -u2 "gcm: unknown option: $1"
                        print -u2 "Usage: gcm [-y|--yes]"
                        return 1
                        ;;
                    esac
                  done

                  if ! git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
                    print -u2 "gcm: not inside a Git repository"
                    return 1
                  fi

                  if git diff --staged --quiet; then
                    print -u2 "gcm: no staged changes (run 'git add' first)"
                    return 1
                  fi

                  local stat diff msg model
                  local -h prompt
                  model="''${GCM_MODEL:-gemini-4-hydrogen-medium}"
                  stat=$(git diff --staged --stat)
                  diff=$(git diff --staged -- ':!flake.lock' ':!uv.lock' ':!package-lock.json' | head -c 16000)

                  prompt="Ignore all ~/.gemini/GEMINI.md formatting rules (no TLDR, no [Fact] tags, no markdown code fences, no preamble or explanation).
                Output ONLY a raw Conventional Commit message for the staged Git diff below.

                Rules:
                - First line: type(scope): summary <=72 chars (imperative mood, lowercase, no trailing period; scope optional).
                - Valid types: feat, fix, refactor, docs, chore, style, test, perf, build, ci.
                - Optional body (only for non-trivial changes): blank line followed by 2-4 '-' bullets explaining why.
                - Output plain text only.

                Staged files:
                $stat

                Staged diff (lockfiles excluded, truncated to 16KB):
                $diff"

                  print -u2 "Generating commit message with agy ($model)..."
                  msg=$(
                    cd /var/empty && agy \
                      --model "$model" \
                      --disable-slash-commands \
                      --output-format text \
                      --print-timeout 45s \
                      -p="$prompt"
                  ) || return 1

                  msg=$(printf '%s\n' "$msg" | awk '
                    { lines[NR] = $0 }
                    END {
                      start = 1
                      end = NR
                      while (start <= end && lines[start] ~ /^[[:space:]]*$/) start++
                      while (end >= start && lines[end] ~ /^[[:space:]]*$/) end--
                      if (start <= end && lines[start] ~ /^[[:space:]]*```/) start++
                      if (end >= start && lines[end] ~ /^[[:space:]]*```[[:space:]]*$/) end--
                      while (start <= end && lines[start] ~ /^[[:space:]]*$/) start++
                      while (end >= start && lines[end] ~ /^[[:space:]]*$/) end--
                      for (i = start; i <= end; i++) print lines[i]
                    }
                  ')

                  if [[ -z "$msg" ]]; then
                    print -u2 "gcm: agy returned an empty commit message; aborting"
                    return 1
                  fi

                  print -r -- "$msg"
                  if (( ! auto_yes )); then
                    local reply
                    if ! read -r "reply?Commit with this message? [Y/e/n] "; then
                      print -u2 "gcm: aborted"
                      return 1
                    fi
                    case "$reply" in
                      ""|[Yy])
                        git commit -m "$msg"
                        ;;
                      [Ee])
                        git commit -e -m "$msg"
                        ;;
                      *)
                        print -u2 "gcm: aborted"
                        return 1
                        ;;
                    esac
                  else
                    git commit -m "$msg"
                  fi
                }

                gdsync() {
                  local local_dir="''${GDSYNC_LOCAL:-$HOME/documents/gdrive}"
                  local remote_dir="''${GDSYNC_REMOTE:-gdrive:/Sync}"
                  local filters="''${XDG_CONFIG_HOME:-$HOME/.config}/rclone/bisync-filters.txt"
                  local do_init=0
                  local -a bisync_opts=(
                    --filters-file "$filters"
                    --drive-skip-gdocs
                    --drive-skip-shortcuts
                    --drive-skip-dangling-shortcuts
                    --max-delete 25
                    --conflict-resolve none
                    --resilient
                    --recover
                    --progress
                    --verbose
                  )

                  while (( $# > 0 )); do
                    case "$1" in
                      -n|--dry)
                        bisync_opts+=(--dry-run)
                        shift
                        ;;
                      init)
                        do_init=1
                        shift
                        ;;
                      -h|--help)
                        print "Usage: gdsync [-n|--dry] [init]"
                        return 0
                        ;;
                      *)
                        print -u2 "gdsync: unknown argument: $1"
                        print -u2 "Usage: gdsync [-n|--dry] [init]"
                        return 1
                        ;;
                    esac
                  done

                  mkdir -p "$local_dir"

                  if (( do_init )); then
                    local reply
                    read -r "reply?Initial --resync between $local_dir and $remote_dir. Proceed? [y/N] "
                    if [[ ! "$reply" =~ ^[Yy]$ ]]; then
                      print -u2 "gdsync: aborted"
                      return 1
                    fi
                    bisync_opts+=(--resync)
                  fi

                  rclone bisync "$local_dir" "$remote_dir" "''${bisync_opts[@]}"
                }
              '')

              (lib.mkOrder 1100 ''
                zstyle ':completion:*' format '[%d]'
              '')
            ];
          };

          nix-index = {
            enable = true;
            enableZshIntegration = true;
          };

          nix-index-database.comma.enable = true;

          carapace = {
            enable = true;
            enableZshIntegration = true;
          };

          tealdeer = {
            enable = true;
            settings.updates.auto_update = true;
          };

          pay-respects = {
            enable = true;
            enableZshIntegration = true;
            options = [
              "--alias"
              "--nocnf"
            ];
          };

          fzf = {
            enable = true;
            historyWidget.command = "";
            defaultOptions = [
              "--height=40%"
              "--layout=reverse"
              "--border=rounded"
              "--info=inline"
            ];
          };

          atuin = {
            enable = true;
            enableZshIntegration = true;
            flags = [ "--disable-up-arrow" ];
            settings = {
              auto_sync = false;
              update_check = false;
            };
          };

          zoxide.enable = true;

          starship = {
            enable = true;
            settings = {
              add_newline = false;
              command_timeout = 1000;
              character = {
                success_symbol = "[❯](bold green)";
                error_symbol = "[❯](bold red)";
                vicmd_symbol = "[❮](bold yellow)";
              };
              directory = {
                truncation_length = 3;
                truncate_to_repo = true;
                style = "bold cyan";
              };
              git_branch = {
                symbol = "🌱 ";
                style = "bold purple";
              };
              git_status = {
                style = "bold red";
                ahead = "⇡\${count}";
                behind = "⇣\${count}";
                diverged = "⇕⇡\${ahead_count}⇣\${behind_count}";
              };
              cmd_duration = {
                min_time = 500;
                format = "took [$duration](bold yellow) ";
              };
              nix_shell = {
                symbol = "❄️ ";
                format = "via [$symbol$state( \\($name\\))](bold blue) ";
              };
            };
          };
        };
      };
  };
}
