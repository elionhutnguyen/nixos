# NIXOS SYSTEM CONFIGURATION (`~/workspace/nixos`)

> **Layer:** Tier 4 — NixOS repo gates.

## Architecture & Edit Rules
- **Stack:** Nix Flakes + Den (`den.aspects.*`) + `import-tree` auto-importing `aspects/`, `hosts/`, `users/` (`_`-prefixed files, e.g., `hosts/elio-laptop/_hardware-configuration.nix`, are manually imported).
- **Entities:** Host `hosts/elio-laptop/default.nix`; User `users/elio.nix`; aspect inventory in `README.md`.

| Path Group | Locations | Rebuild / Git Rule |
| :--- | :--- | :--- |
| **Live-Symlinked** (`mkOutOfStoreSymlink`) | `config/mango/config.conf`, `config/nvim/init.lua`, `config/cheatsheet/*.toml`, `config/gemini/GEMINI.md` | Edits need no rebuild; new entries need `nh os switch`. |
| **System / Flake** | `flake.nix`, `aspects/`, `hosts/`, `users/`, `scripts/` | Needs `nh os switch`. Always remind user to `git add` new files so Flakes sees them. |

## Conventions, Privacy & Command Guardrails
- **Repo Boundaries & Privacy:** Prefer standard NixOS/Home Manager options over custom overlays, wrappers, or imperative installs; omit cross-platform boilerplate in OS-specific scripts. Keep project Python envs in `uv` (`nix-ld` + `UV_PYTHON_PREFERENCE=only-managed`), never packaged in Nix or installed globally. **Hard rule:** never place Career/Scholarship strategy or private reference files in this repo (not even under `config/gemini/`); confirm repo visibility before committing `config/gemini/`.
- **Allowed Non-Mutating Checks *(no repo writes; built-in read-only file/search tools exempt)*:**
  - **Git:** `git status`, `git diff`, `git log`, `git show`
  - **Linters:** `fd -e nix -X nixfmt --check`, `statix check .`, `deadnix .`, `shellcheck`, `shfmt -d`, `stylua --check config/nvim/init.lua`, `ruff check --no-cache scripts/keys.py`
  - **Nix *(append `--no-update-lock-file --no-write-lock-file --no-allow-import-from-derivation --offline` to all four; needs cached inputs)*:** `nix eval`, `nix flake show`, `nix flake metadata`, `nix flake check --no-build`
- **Default-Deny *(hand to user / require explicit confirmation)*:** Any unlisted shell command (e.g., `nh os *`, `nixos-rebuild`, `home-manager`, `nix build/shell/run/develop/update/lock/store`, `nix flake check` without `--no-build`, `nix-env`/`nix profile`, `uv *`, `sudo`, `--impure`).
