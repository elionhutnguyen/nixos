# NIXOS SYSTEM CONFIGURATION (`~/workspace/nixos`)

## Architecture & Edit Rules
- **Stack:** Nix Flakes + Den (`den.aspects.*`) + `import-tree` auto-importing `aspects/`, `hosts/`, and `users/` (`_`-prefixed files like `hosts/elio-laptop/_hardware-configuration.nix` are skipped and imported manually).
- **Entities:** Host `hosts/elio-laptop/default.nix` (13 host aspects); User `users/elio.nix` (8 user aspects); overview in `README.md`.
- **Live-Symlinked (`mkOutOfStoreSymlink` — no rebuild):** `config/niri/config.kdl`, `config/hypr/hyprland.lua`, `config/nvim/init.lua`, `config/cheatsheet/*.toml`, `config/gemini/GEMINI.md`.
- **Rebuild-Required (`nh os switch`):** `flake.nix`, `aspects/`, `hosts/`, `users/`, `scripts/`. Always remind the user to `git add` newly created files so Nix Flakes sees them.

## NixOS Conventions & Command Guardrails
- **OOTB Defaults:** Prefer standard NixOS/Home Manager options over custom overlays/wrappers; skip cross-platform boilerplate for OS-specific scripts. Keep project Python environments in `uv` (`nix-ld` + `UV_PYTHON_PREFERENCE=only-managed`), not globally.
- **Allowed Read-Only Checks:** `fd -e nix -X nixfmt --check`, `statix check .`, `deadnix .`, `shellcheck`, `shfmt -d`, `stylua --check config/nvim/init.lua`, `ruff check scripts/keys.py`, `nix eval`, `nix flake show`, `nix flake metadata` (for all three, always add `--no-write-lock-file`).
- **Blocked Without Confirmation (Hand Commands to User):** `nh os build/switch/boot/test`, `nixos-rebuild`, `nix build`, `nix shell`, `nix run`, `nix develop`, `nix flake check` (without `--no-build`), `nix flake update`, `nix flake lock`, `nix-env`, `nix profile`, `nix-collect-garbage`, `uv tool install`, `uv pip`.
