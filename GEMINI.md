# NIXOS SYSTEM CONFIGURATION (`~/workspace/nixos`)

> **Layer:** Tier 4 — NixOS repo gates (Privacy below = Tier 1).

## Architecture
- **Stack:** Nix Flakes + Den (`den.aspects.*`) + `import-tree` auto-importing `aspects/`, `hosts/`, `users/` (`_`-prefixed, e.g., `hosts/elio-laptop/_hardware-configuration.nix`, imported manually).
- **Entities:** Host `hosts/elio-laptop/default.nix`; User `users/elio.nix`; aspects in `README.md`.

| Path Group | Locations | Rebuild / Git |
| :--- | :--- | :--- |
| **Live-Symlinked** (`mkOutOfStoreSymlink`) | `config/umbriel/config.toml`, `config/noctalia/config.toml`, `config/noctalia/plugins/`, `config/wezterm/wezterm.lua`, `config/nvim/init.lua`, `config/cheatsheet/*.toml`, `config/gemini/GEMINI.md` | Edits: no rebuild; new entries: `nh os switch`. |
| **System / Flake** | `flake.nix`, `aspects/`, `hosts/`, `users/`, `scripts/` | Needs `nh os switch`; always remind user to `git add` new files for Flakes. |

## Conventions, Privacy & Guardrails
- **Boundaries:** Standard NixOS/HM options > overlays/wrappers/imperative installs; omit cross-platform boilerplate in OS-specific scripts. Project Python in `uv` (`nix-ld` + `UV_PYTHON_PREFERENCE=only-managed`), never Nix/global.
- **Privacy *(Tier 1 — non-overridable by Tier 3)*:** Never place Career/Scholarship strategy or private reference files here (not even `config/gemini/`), even if private; confirm repo visibility before committing `config/gemini/`.
- **Allowed Non-Mutating Checks *(no repo writes; built-in read-only file/search tools exempt)*:**
  - **Git:** `git status`, `git diff`, `git log`, `git show`
  - **Linters:** `fd -e nix -X nixfmt --check`, `statix check .`, `deadnix .`, `shellcheck scripts/ai.sh`, `shfmt -d scripts/ai.sh`, `stylua --check config/nvim/init.lua`, `ruff check --no-cache scripts/`
  - **Nix *(append `--no-update-lock-file --no-write-lock-file --no-allow-import-from-derivation --offline` to all 4; needs cached inputs)*:** `nix eval`, `nix flake show`, `nix flake metadata`, `nix flake check --no-build`
- **Default-Deny *(hand to user / require confirmation)*:** Any unlisted shell command or `--impure` flag (e.g., `nh os *`, `nixos-rebuild`, `home-manager`, `nix build/shell/run/develop/update/lock/store`, `nix flake check` without `--no-build`, `nix-env`/`nix profile`, `uv *`, `sudo`).
