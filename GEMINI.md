# NIXOS SYSTEM CONFIGURATION (`~/workspace/nixos`)

## Architecture & Edit Rules
- **Stack:** Nix Flakes + Den (`den.aspects.*`) + `import-tree` auto-importing `aspects/`, `hosts/`, and `users/` (`_`-prefixed files like `hosts/elio-laptop/_hardware-configuration.nix` are skipped and imported manually).
- **Entities:** Host `hosts/elio-laptop/default.nix`; User `users/elio.nix`; aspect inventory and overview in `README.md`.
- **Live-Symlinked (`mkOutOfStoreSymlink` — editing existing files needs no rebuild; new entries require `nh os switch`):** `config/mango/config.conf`, `config/nvim/init.lua`, `config/cheatsheet/*.toml`, `config/gemini/GEMINI.md`.
- **Rebuild-Required (`nh os switch`):** `flake.nix`, `aspects/`, `hosts/`, `users/`, `scripts/`. Always remind the user to `git add` newly created files so Nix Flakes sees them.

## NixOS Conventions & Command Guardrails
- **Repo Boundaries:** Use standard NixOS/Home Manager options over custom overlays, wrappers, or imperative installs; skip cross-platform boilerplate in OS-specific scripts. Keep project Python environments in `uv` (`nix-ld` + `UV_PYTHON_PREFERENCE=only-managed`), not packaged in Nix or installed globally.
- **Allowed Read-Only Checks (Allowlist):** `fd -e nix -X nixfmt --check`, `statix check .`, `deadnix .`, `shellcheck`, `shfmt -d`, `stylua --check config/nvim/init.lua`, `ruff check scripts/keys.py`, plus `nix eval`, `nix flake show`, `nix flake metadata`, and `nix flake check --no-build` *(for all four Nix commands, always append `--no-update-lock-file --no-write-lock-file --no-allow-import-from-derivation --offline`; runs only against already-locked, cached inputs—local flake tree copies to `/nix/store` are expected)*.
- **Default-Deny (Hand All Other Commands to User):** Any command not listed in the allowlist above requires explicit confirmation (e.g., `nh os *`, `nixos-rebuild`, `home-manager`, `nix build/shell/run/develop/copy/repl/store`, `nix-shell`, `nix flake check` without `--no-build`, `nix flake update/lock/init/new`, `nix-env`, `nix profile`, `nix-collect-garbage`, `uv sync/add/run/tool/pip`, `sudo`, or `--impure`).
