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
        fd = lib.getExe pkgs.fd;
        bat = lib.getExe pkgs.bat;
        ls = lib.getExe' pkgs.coreutils "ls";
      in
      {
        imports = [ inputs.nix-index-database.homeModules.default ];

        programs = {
          zsh = {
            enable = true;
            dotDir = "${config.xdg.configHome}/zsh";
            defaultKeymap = "viins";

            shellAliases = {
              ns = "nix-search-tv print | fzf --preview 'nix-search-tv preview {}' --scheme history";
              ff = "fastfetch";
              lg = "lazygit";
            };

            autosuggestion = {
              enable = true;
              strategy = [ "history" ];
            };

            completionInit = ''
              autoload -Uz compinit
              () {
                local zcompdump="''${ZDOTDIR:-$HOME}/.zcompdump"
                local -a fresh=($zcompdump(Nmh-24))
                if (( $#fresh )); then
                  compinit -C -d "$zcompdump"
                else
                  compinit -d "$zcompdump"
                fi
              }
            '';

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
                export KEYTIMEOUT=10

                # Native Zsh Vi text objects & surround (no zsh-vi-mode plugin)
                autoload -Uz select-bracketed select-quoted surround
                zle -N select-bracketed
                zle -N select-quoted
                zle -N delete-surround surround
                zle -N add-surround surround
                zle -N change-surround surround
                for km in viopp visual; do
                  bindkey -M $km -- '-' vi-up-line-or-history
                  for c in {a,i}''${(s..)^:-\'\"\`\|,./:;=+@}; do
                    bindkey -M $km $c select-quoted
                  done
                  for c in {a,i}''${(s..)^:-'()[]{}<>bB'}; do
                    bindkey -M $km $c select-bracketed
                  done
                done
                bindkey -M vicmd cs change-surround
                bindkey -M vicmd ds delete-surround
                bindkey -M vicmd ys add-surround
                bindkey -M visual S add-surround

                # Cursor shape per Vi mode: blinking beam in Insert, block in Normal
                zle-keymap-select() {
                  if [[ "$KEYMAP" == vicmd ]]; then
                    printf '\e[1 q'
                  else
                    printf '\e[5 q'
                  fi
                }
                zle-line-init() {
                  printf '\e[5 q'
                }
                zle -N zle-keymap-select
                zle -N zle-line-init

                # Yank in Vi Normal mode straight to Wayland clipboard
                vi-yank-wl() {
                  zle .vi-yank
                  if [[ -n "''${WAYLAND_DISPLAY:-}" ]]; then
                    printf '%s' "$CUTBUFFER" | ${wlCopy}
                  fi
                }
                vi-yank-whole-line-wl() {
                  zle .vi-yank-whole-line
                  if [[ -n "''${WAYLAND_DISPLAY:-}" ]]; then
                    printf '%s' "$CUTBUFFER" | ${wlCopy}
                  fi
                }
                zle -N vi-yank-wl
                zle -N vi-yank-whole-line-wl
                bindkey -M vicmd y vi-yank-wl
                bindkey -M vicmd Y vi-yank-whole-line-wl

                bindkey -M viins '^?'      backward-delete-char
                bindkey -M viins '^H'      backward-delete-char
                bindkey -M viins '^[[1;5C' forward-word
                bindkey -M viins '^[[1;5D' backward-word
                bindkey -M viins '^[[3~'   delete-char
                bindkey -M viins '^[[H'    beginning-of-line
                bindkey -M viins '^[[1~'   beginning-of-line
                bindkey -M viins '^[OH'    beginning-of-line
                bindkey -M viins '^[[F'    end-of-line
                bindkey -M viins '^[[4~'   end-of-line
                bindkey -M viins '^[OF'    end-of-line

                # Edit command line in $EDITOR (Ctrl+x Ctrl+e in Insert, v in Normal)
                autoload -Uz edit-command-line
                zle -N edit-command-line
                bindkey -M viins '^X^E' edit-command-line
                bindkey -M vicmd 'v'    edit-command-line

                # Copy current command line to Wayland clipboard (Ctrl+x y)
                copy-command-line() {
                  if [[ -z "''${WAYLAND_DISPLAY:-}" ]]; then
                    zle -M "No Wayland display (WAYLAND_DISPLAY unset)"
                    return
                  fi
                  if [[ -n "$BUFFER" ]]; then
                    printf '%s' "$BUFFER" | ${wlCopy}
                    zle -M "Copied command line to clipboard"
                  fi
                }
                zle -N copy-command-line
                bindkey -M viins '^Xy' copy-command-line

                # Prefix-filtered history search on Up/Down arrows (CSI & SS3 for WezTerm)
                autoload -Uz up-line-or-beginning-search down-line-or-beginning-search
                zle -N up-line-or-beginning-search
                zle -N down-line-or-beginning-search
                bindkey -M viins '^[[A' up-line-or-beginning-search
                bindkey -M viins '^[OA' up-line-or-beginning-search
                bindkey -M viins '^[[B' down-line-or-beginning-search
                bindkey -M viins '^[OB' down-line-or-beginning-search
              '')

              (lib.mkOrder 1500 ''
                if [[ -t 1 && -z "''${NO_FASTFETCH:-}" && -z "''${NVIM:-}" && -z "''${VSCODE_INJECTION:-}" && -z "''${IN_NIX_SHELL:-}" && -z "''${YAZI_LEVEL:-}" && "$TERM" != "dumb" ]] && (( $+commands[fastfetch] )); then
                  fastfetch
                fi
              '')
            ];
          };

          nix-index = {
            enable = true;
            enableZshIntegration = true;
          };

          nix-index-database.comma.enable = true;

          tealdeer = {
            enable = true;
            settings.updates.auto_update = true;
          };

          fzf = {
            enable = true;
            defaultCommand = "${fd} --type f --hidden --follow --exclude .git";
            fileWidget = {
              command = "${fd} --type f --hidden --follow --exclude .git";
              options = [ "--preview '${bat} --color=always --style=numbers --line-range=:200 {}'" ];
            };
            changeDirWidget = {
              command = "${fd} --type d --hidden --follow --exclude .git";
              options = [ "--preview '${ls} -1 --color=always {}'" ];
            };
            historyWidget.command = "";
            defaultOptions = [
              "--height=40%"
              "--layout=reverse"
              "--border=rounded"
              "--info=inline"
              "--prompt=❯ "
              "--pointer=▌"
              "--marker=✓"
              "--separator=─"
              "--scrollbar=│"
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
                symbol = " ";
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
                symbol = " ";
                format = "via [$symbol$state( \\($name\\))](bold blue) ";
              };
            };
          };
        };
      };
  };
}
