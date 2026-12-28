# NIXOS OVERLAY

## Architecture & Conventions
- **Pattern:** Nix Flakes with auto-imported modules (`_`-prefixed files imported manually); inspect repo for active hosts, users, & symlink targets.
- **Host Scope:** Keep shared configs host-agnostic; isolate machine-specific logic strictly to its single host.
- **Rebuild:** Live-symlinked configs (`mkOutOfStoreSymlink`) apply instantly; new symlinks & Flake/system changes require a rebuild.
- **Boundaries:** Prefer standard NixOS/Home-Manager options over overlays, wrappers, or imperative installs; keep project Python in `uv` (not global Nix); check repo visibility before committing/sharing.

## Read-Only Checks & Execution Gate
- **Allowed Read-Only:** Non-mutating Git inspection, check/diff-only linters *(no cache/writes)*, & Nix queries (`eval`, `flake show/metadata`, `flake check --no-build`) strictly with `--offline --no-update-lock-file --no-write-lock-file --no-allow-import-from-derivation`.
- **Gate Split:** Core `execute` unlocks planned repo file edits **only** (no shell, system, or Git mutations).
- **Hand to User *(separate confirmation required)*:** Unlisted commands, `--impure`, rebuilds/switches, Nix builds/updates/shells, package managers (`uv`, `nix profile`), Git writes, or `sudo`.
- **Scope:** Agent-session gates only; don't duplicate them in repo scripts when native sandbox/NixOS options suffice.
