# aspects/vcs.nix
# Aspect: Git VCS suite with Delta, LazyGit, GH & standalone AI commit helper (gcm)
_: {
  den.aspects.vcs.homeManager =
    { config, pkgs, ... }:
    let
      sshSigningKey = "${config.home.homeDirectory}/.ssh/id_ed25519.pub";

      gcm = pkgs.writeShellApplication {
        name = "gcm";
        runtimeInputs = [
          pkgs.git
          pkgs.gawk
          pkgs.gnugrep
          pkgs.coreutils
        ];
        text = ''
          auto_yes=0
          while (( $# > 0 )); do
            case "$1" in
              -y|--yes)
                auto_yes=1
                shift
                ;;
              -h|--help)
                printf '%s\n' "Usage: gcm [-y|--yes]"
                exit 0
                ;;
              *)
                printf '%s\n' "gcm: unknown option: $1" >&2
                printf '%s\n' "Usage: gcm [-y|--yes]" >&2
                exit 1
                ;;
            esac
          done

          if ! command -v agy >/dev/null 2>&1; then
            printf '%s\n' "gcm: 'agy' not found in PATH" >&2
            exit 1
          fi

          if ! git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
            printf '%s\n' "gcm: not inside a Git repository" >&2
            exit 1
          fi

          if git diff --staged --quiet; then
            printf '%s\n' "gcm: no staged changes (run 'git add' first)" >&2
            exit 1
          fi

          model="''${GCM_MODEL:-gemini-4-hydrogen-medium}"
          stat=$(git diff --staged --stat)
          full_diff=$(git diff --staged -- ':!flake.lock' ':!uv.lock' ':!package-lock.json' || true)
          if printf '%s\n%s\n' "$stat" "$full_diff" | grep -Eq '((^|[^A-Za-z0-9_-])(sk-[A-Za-z0-9_-]{16,}|nvapi-[A-Za-z0-9_-]{16,}|AIza[0-9A-Za-z_-]{35}|gh[pousr]_[A-Za-z0-9]{20,}|github_pat_[A-Za-z0-9_]{22,}|(AKIA|ASIA)[0-9A-Z]{16}|xox[baprs]-[A-Za-z0-9-]{10,}|hf_[A-Za-z0-9]{20,}|eyJ[A-Za-z0-9_-]{10,}\.eyJ)|-----BEGIN [A-Z ]*PRIVATE KEY-----)'; then
            printf '%s\n' "gcm: possible secret/API key/private key detected in staged changes; aborting" >&2
            exit 1
          fi
          diff=$(printf '%s\n' "$full_diff" | awk -v max=16000 '{ rem = max - n; if (rem <= 0) exit; line = $0 "\n"; if (length(line) > rem) { printf "%s", substr(line, 1, rem); exit } printf "%s", line; n += length(line) }')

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

          printf '%s\n' "Generating commit message with agy ($model)..." >&2
          msg=$(
            cd /var/empty && agy \
              --model "$model" \
              --sandbox \
              --settings '{"allowNonWorkspaceAccess":false,"permissions":{"deny":["read_file(*)","write_file(*)","command(*)","read_url(*)","execute_url(*)","download_url(*)"]}}' \
              --disable-slash-commands \
              --output-format text \
              --print-timeout 45s \
              -p="$prompt"
          )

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
            printf '%s\n' "gcm: agy returned an empty commit message; aborting" >&2
            exit 1
          fi

          printf '%s\n' "$msg"
          if (( ! auto_yes )); then
            if ! read -r -p "Commit with this message? [Y/e/n] " reply; then
              printf '%s\n' "gcm: aborted" >&2
              exit 1
            fi
            case "$reply" in
              ""|[Yy])
                git commit -m "$msg"
                ;;
              [Ee])
                git commit -e -m "$msg"
                ;;
              *)
                printf '%s\n' "gcm: aborted" >&2
                exit 1
                ;;
            esac
          else
            git commit -m "$msg"
          fi
        '';
      };
    in
    {
      home.packages = [ gcm ];

      services.ssh-agent.enable = true;

      programs = {
        ssh = {
          enable = true;
          enableDefaultConfig = false;
          settings = {
            "*" = {
              AddKeysToAgent = "yes";
            };
          };
        };

        delta = {
          enable = true;
          enableGitIntegration = true;
          options = {
            navigate = true;
            side-by-side = true;
            line-numbers = true;
            decorations = {
              commit-decoration-style = "bold yellow box ul";
              file-style = "bold cyan ul";
              file-decoration-style = "none";
              hunk-header-decoration-style = "cyan box ul";
            };
          };
        };

        git = {
          enable = true;

          signing = {
            format = "ssh";
            key = sshSigningKey;
            signByDefault = true;
          };

          ignores = [
            "result"
            "result-*"
            "*.swp"
            ".DS_Store"
          ];

          settings = {
            url."git@github.com:" = {
              pushInsteadOf = "https://github.com/";
              insteadOf = "ssh://git@github.com/";
            };

            init.defaultBranch = "main";
            core = {
              editor = "nvim";
              autocrlf = "input";
              untrackedCache = true;
            };

            diff = {
              algorithm = "histogram";
              colorMoved = "default";
              mnemonicPrefix = true;
              renames = true;
            };

            fetch = {
              prune = true;
              pruneTags = true;
              all = true;
            };

            pull.rebase = true;
            push = {
              default = "simple";
              autoSetupRemote = true;
              followTags = true;
            };

            rebase = {
              autoSquash = true;
              autoStash = true;
              updateRefs = true;
            };

            rerere = {
              enabled = true;
              autoupdate = true;
            };

            merge.conflictstyle = "zdiff3";
            commit.verbose = true;
            help.autocorrect = "prompt";

            alias = {
              st = "status -sb";
              lg = "log --graph --abbrev-commit --decorate --format=format:'%C(bold blue)%h%C(reset) - %C(bold green)(%ar)%C(reset) %C(white)%s%C(reset) %C(dim white)- %an%C(reset)%C(auto)%d%C(reset)'";
              unstage = "restore --staged";
            };
          };
        };

        gh = {
          enable = true;
          gitCredentialHelper.enable = true;
          settings = {
            git_protocol = "ssh";
            editor = "nvim";
            prompt = "enabled";
          };
        };

        lazygit = {
          enable = true;
          # Disabled so HM does not emit `function lg()` colliding with Zsh's `lg` alias
          enableZshIntegration = false;
          settings = {
            git.diffRenderers = [
              { command = "delta --{{colorScheme}} --paging=never"; }
            ];
            customCommands = [
              {
                key = "<c-g>";
                context = "files";
                description = "AI commit staged changes (gcm)";
                command = "gcm";
                output = "terminal";
              }
            ];
          };
        };
      };
    };
}
