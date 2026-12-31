# aspects/ai.nix
# Aspect: Google Antigravity CLI (`agy`), unified `ai` CLI & RTD3-safe socket-activated Ollama
_: {
  den.aspects.ai.homeManager =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      home = config.home.homeDirectory;
      globalGemini = "${home}/workspace/nixos/config/gemini/GEMINI.md";
      localWorkerRule = "${home}/workspace/nixos/config/gemini/rules/local-worker.md";

      sensitiveDirs = map (rel: "${home}/${rel}") [
        ".ssh"
        ".config/rclone"
        ".config/gh"
        ".config/ai"
        ".config/syncthing"
        ".config/npm"
        ".config/docker"
        ".local/share/gnupg"
        ".local/share/keyrings"
      ];

      postFormatScript = pkgs.writeShellApplication {
        name = "agy-post-format";
        runtimeInputs = [
          pkgs.jq
          pkgs.nixfmt
          pkgs.ruff
          pkgs.stylua
          pkgs.shfmt
        ];
        text = ''
          payload=$(cat)
          {
            IFS= read -r err || true
            IFS= read -r cwd || true
            IFS= read -r path || true
          } < <(
            printf '%s' "$payload" | jq -r '
              (if .error then "1" else "" end),
              (.cwd // .workspacePaths[0] // ""),
              (.toolCall.args.Path // .toolCall.args.path // "")
            ' 2>/dev/null || true
          )
          if [ -n "$err" ]; then
            printf '{}\n'
            exit 0
          fi
          if [ -n "$path" ] && [ "''${path#/}" = "$path" ] && [ -n "$cwd" ]; then
            path="$cwd/$path"
          fi
          if [ -n "$path" ] && [ -f "$path" ]; then
            case "$path" in
              *.nix)  nixfmt -- "$path" >/dev/null 2>&1 || true ;;
              *.py)   ruff format --no-cache -- "$path" >/dev/null 2>&1 || true ;;
              *.lua)  stylua -- "$path" >/dev/null 2>&1 || true ;;
              *.luau) stylua -- "$path" >/dev/null 2>&1 || true ;;
              *.sh)   shfmt -w -- "$path" >/dev/null 2>&1 || true ;;
            esac
          fi
          printf '{}\n'
        '';
      };

      ollamaWait = pkgs.writeShellScript "ollama-wait" ''
        for _ in $(${pkgs.coreutils}/bin/seq 1 75); do
          if ${lib.getExe pkgs.curl} -sf http://127.0.0.1:11435/api/tags >/dev/null 2>&1; then
            exit 0
          fi
          ${pkgs.coreutils}/bin/sleep 0.2
        done
        exit 1
      '';

      ai = pkgs.writeShellApplication {
        name = "ai";
        runtimeInputs = with pkgs; [
          bash
          repomix
          fd
          python3
          wl-clipboard
          util-linux
          xdg-utils
          libnotify
          coreutils
          gnugrep
          gnused
          gawk
        ];
        runtimeEnv = {
          SECRET_SCAN_SCRIPT = "${../scripts/secret-scan.sh}";
          SECRET_PATTERNS_FILE = "${../scripts/secret-patterns.txt}";
        };
        text = builtins.readFile ../scripts/ai.sh;
      };

      localWorkerMcp = pkgs.writeShellApplication {
        name = "local-worker-mcp";
        runtimeInputs = [
          pkgs.python3
          pkgs.systemd
        ];
        runtimeEnv = {
          SECRET_PATTERNS_FILE = "${../scripts/secret-patterns.txt}";
          SENSITIVE_DIRS_FILE = "${pkgs.writeText "sensitive-dirs.json" (builtins.toJSON sensitiveDirs)}";
        };
        text = ''
          exec python3 -B ${../scripts/local-worker-mcp.py} "$@"
        '';
      };
    in
    {
      xdg.configFile."repomix/repomix.config.json".text = builtins.toJSON {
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

      home = {
        packages = [
          ai
          pkgs.ollama-cuda
        ];
        sessionVariables.OLLAMA_MODELS = "${config.xdg.dataHome}/ollama/models";
        file = {
          ".gemini/GEMINI.md".source = config.lib.file.mkOutOfStoreSymlink globalGemini;
          ".gemini/config/rules/local-worker.md".source = config.lib.file.mkOutOfStoreSymlink localWorkerRule;
          ".gemini/config/hooks.json".text = builtins.toJSON {
            elio-guardrails = {
              PostToolUse = [
                {
                  matcher = "write_file|edit_file";
                  hooks = [
                    {
                      type = "command";
                      command = lib.getExe postFormatScript;
                      timeout = 20;
                    }
                  ];
                }
              ];
            };
          };
        };
      };

      systemd.user = {
        sockets.ollama-proxy = {
          Socket.ListenStream = "127.0.0.1:11434";
          Install.WantedBy = [ "sockets.target" ];
        };

        services = {
          ollama-proxy = {
            Unit = {
              Description = "Idle-stopping proxy for Ollama";
              Requires = [
                "ollama.service"
                "ollama-proxy.socket"
              ];
              After = [
                "ollama.service"
                "ollama-proxy.socket"
              ];
            };
            Service = {
              Type = "notify";
              ExecStart = "${pkgs.systemd}/lib/systemd/systemd-socket-proxyd --exit-idle-time=3m 127.0.0.1:11435";
            };
          };

          ollama = {
            Unit = {
              Description = "On-demand Ollama server (RTD3-safe)";
              StopWhenUnneeded = true;
            };
            Service = {
              Type = "simple";
              Environment = [
                "OLLAMA_HOST=127.0.0.1:11435"
                "OLLAMA_MODELS=${config.xdg.dataHome}/ollama/models"
                "OLLAMA_KEEP_ALIVE=3m"
                "OLLAMA_FLASH_ATTENTION=1"
                "OLLAMA_KV_CACHE_TYPE=q8_0"
                "OLLAMA_MAX_LOADED_MODELS=1"
              ];
              ExecStart = "${lib.getExe pkgs.ollama-cuda} serve";
              ExecStartPost = "${ollamaWait}";
              TimeoutStartSec = 20;
            };
          };
        };
      };

      programs.antigravity-cli = {
        enable = true;

        # Merge declarative settings into a writable file on activation so
        # Google AI Pro OAuth sign-in can persist auth state in settings.json.
        mutableSettings = true;

        mcpServers = {
          nixos = {
            command = lib.getExe' pkgs.uv "uvx";
            args = [ "mcp-nixos" ];
          };
          context7 = {
            serverUrl = "https://mcp.context7.com/mcp";
          };
          local_worker = {
            command = lib.getExe localWorkerMcp;
          };
        };

        permissions = {
          allow = [
            "read_file(/nix)"
            "read_file(/run/current-system)"
            "read_file(/run/booted-system)"
            "read_file(/run/opengl-driver)"
            "read_file(/etc)"
            "write_file(/tmp)"
            "command(nixfmt)"
            "command(statix)"
            "command(deadnix)"
            "command(shellcheck)"
            "command(shfmt)"
            "command(stylua)"
            "command(ruff)"
            "command(basedpyright)"
            "command(tokei)"
            "command(umbriel config validate)"
            "command(repo-check)"
            "command(git status)"
            "command(git diff)"
            "command(git log)"
            "command(git show)"
            "command(git rev-parse)"
            "command(fd)"
            "command(rg)"
          ];

          # Terminal sandbox requires absolute paths for global read_file/write_file deny rules
          # (relative paths like `.env` or `data/` cause `sandbox configuration error: non-absolute file path`).
          deny =
            (lib.concatMap (d: [
              "read_file(${d})"
              "write_file(${d})"
            ]) sensitiveDirs)
            ++ [
              "read_file(${home}/.netrc)"
              "write_file(${home}/.netrc)"
              "read_file(${home}/.git-credentials)"
              "write_file(${home}/.git-credentials)"
              "command(rm)"
              "command(unlink)"
              "command(shred)"
              "command(sudo)"
              "command(gh auth token)"
              "command(nix-env)"
              "command(nix profile)"
              "command(nix-collect-garbage)"
              "command(uv tool install)"
              "command(uv pip)"
            ];

          ask = [
            "command(sh)"
            "command(bash)"
            "command(zsh)"
            "command(xargs)"
            "command(env)"
            "command(git add)"
            "command(git commit)"
            "command(git checkout)"
            "command(git switch)"
            "command(git restore)"
            "command(git reset)"
            "command(git merge)"
            "command(git rebase)"
            "command(git cherry-pick)"
            "command(git revert)"
            "command(git stash)"
            "command(git tag)"
            "command(git pull)"
            "command(git fetch)"
            "command(git mv)"
            "command(git rm)"
            "command(git config)"
            "command(git remote)"
            "command(git push)"
            "command(git reset --hard)"
            "command(git clean)"
            "command(gh repo delete)"
            "command(gh pr merge)"
            "command(gh release)"
            "command(gh api)"
            "command(nh)"
            "command(nixos-rebuild)"
            "command(nix eval)"
            "command(nix flake show)"
            "command(nix flake metadata)"
            "command(nix flake check)"
            "command(nix build)"
            "command(nix run)"
            "command(nix develop)"
            "command(nix shell)"
            "command(nix flake update)"
            "command(nix flake lock)"
            "command(rclone)"
          ];
        };

        settings = {
          agentMode = "accept-edits";
          enableTerminalSandbox = true;
          toolPermission = "proceed-in-sandbox";
          allowNonWorkspaceAccess = false;
          altScreenMode = "never";
          artifactReviewPolicy = "always-proceed";
          showTips = false;
          showFeedbackSurvey = false;
          notifications = true;
          pickerGrouping = "grouped";
          editor = "nvim";
          useTerminalCursor = true;
          colorScheme = "terminal";
          usageIndicators = [
            "context"
            "quota"
            "reset"
          ];
          editorMode = "vim";
          vimInsertFirst = true;
          verbosity = "medium";
          useG1Credits = false;
          runningLightSpeed = "off";
          copyOnSelect = false;
        };
      };
    };
}
