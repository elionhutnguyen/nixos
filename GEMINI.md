# NIXOS SYSTEM CONFIGURATION (`~/workspace/nixos`)

## Architecture & Layout
- **Stack:** Nix Flakes + Den (`den.aspects.*`) + `import-tree` auto-importing `aspects/`, `hosts/`, and `users/` (files prefixed with `_` like `hosts/elio-laptop/_hardware-configuration.nix` are skipped by `import-tree` and imported manually).
- **Entities:** Host `hosts/elio-laptop/default.nix` (13 host aspects); User `users/elio.nix` (8 user aspects); overview in `README.md`.
- **Live-Symlinked (`mkOutOfStoreSymlink` — no rebuild):** `config/niri/config.kdl`, `config/hypr/hyprland.lua`, `config/nvim/init.lua`, `config/cheatsheet/*.toml`, `config/gemini/GEMINI.md`.
- **Rebuild-Required (`nh os switch`):** `flake.nix`, `aspects/`, `hosts/`, `users/`, `scripts/`. Always remind the user to `git add` newly created files so Nix Flakes can see them.
- **Auto-Generated Docs Guardrail:** Never hand-edit `docs/*.md`; edit `config/cheatsheet/*.toml` or real configs, then regenerate via `python3 scripts/keys.py --export-docs docs` (or `keys --export-docs`).

## NixOS Conventions & Guardrails
- **OOTB Simplicity:** Prefer standard NixOS/Home Manager options over custom overlays or redundant wrappers; skip cross-platform boilerplate for OS-specific Nix/shell scripts. Keep project Python environments in `uv` (`nix-ld` + `UV_PYTHON_PREFERENCE=only-managed`) instead of adding project libraries globally.
- **Allowed Read-Only Static Checks:** Prefer already-installed checks (`fd -e nix -X nixfmt --check`, `statix check .`, `deadnix .`, `shellcheck`, `shfmt -d`, `stylua --check config/nvim/init.lua`, `ruff check scripts/keys.py`, `nix eval`, `nix flake show`, `nix flake metadata`) and `/tmp` for scratch files.
- **Blocked Without Explicit User Confirmation (Hand Commands to User):** Never run `nh os build/switch/boot/test`, `nixos-rebuild`, `nix build`, `nix shell`, `nix run`, `nix develop`, `nix flake check` (without `--no-build`), `nix flake update`, `nix flake lock`, `nix-env`, `nix profile`, `nix-collect-garbage`, `uv tool install`, or `uv pip`.
