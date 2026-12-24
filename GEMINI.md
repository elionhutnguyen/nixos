# NIXOS OVERLAY

## Architecture & Conventions
- **Pattern:** Nix Flakes with auto-imported modules (`_`-prefixed files imported manually); inspect the repo for active hosts, users, & symlink targets.
- **Host Scope:** Shared configs apply across multiple hosts; host-specific configs belong strictly to that single host—never put machine-specific logic in shared configs.
- **Rebuild:** Live-symlinked configs (`mkOutOfStoreSymlink`) apply instantly; new symlinks & Flake/system changes require a rebuild.
- **Boundaries:** Prefer standard NixOS/Home-Manager options over overlays, wrappers, or imperative installs. Keep project Python in `uv`, not global Nix. Verify repo visibility before committing/sharing configs.

## Read-Only Checks & Execution Gate
- **Allowed Read-Only:** Non-mutating Git inspection, repo linters in check/diff-only mode *(no cache/writes)*, & read-only Nix queries (`eval`, `flake show/metadata`, `flake check --no-build`) strictly with `--offline --no-update-lock-file --no-write-lock-file --no-allow-import-from-derivation`.
- **Gate Split:** Core `execute` unlocks planned repo file edits **only**—never shell, system, or Git mutations.
- **Hand to User *(Never auto-run without separate confirmation)*:** Unlisted commands, `--impure`, rebuilds/switches, Nix builds/updates/shells, package managers (`uv`, `nix profile`), Git writes, or `sudo`.
- **Scope:** Agent-session gates only; don't duplicate them in repo scripts when native sandbox/NixOS options suffice.
