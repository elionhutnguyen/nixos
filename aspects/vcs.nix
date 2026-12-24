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
          pkgs.bash
          pkgs.git
          pkgs.gawk
          pkgs.gnugrep
          pkgs.coreutils
          pkgs.curl
          pkgs.jq
          pkgs.wl-clipboard
          pkgs.xdg-utils
          pkgs.util-linux
        ];
        runtimeEnv = {
          SECRET_SCAN_SCRIPT = "${../scripts/secret-scan.sh}";
        };
        text = builtins.readFile ../scripts/gcm.sh;
      };
    in
    {
      home.packages = [
        gcm
        pkgs.difftastic
      ];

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
              difft = "-c diff.external=difft diff";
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
