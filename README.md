# Elio's NixOS Configuration (`~/workspace/nixos`)

Declarative NixOS config using **Nix Flakes**, **Den** (aspects), **`import-tree`** (auto-discovery), and **Home Manager** for AMD + NVIDIA hybrid laptops (`loq`, `tuf`) running **Umbriel** + **Noctalia v5**.

## Mental Model
- **Flakes (`flake.nix` + `flake.lock`):** Pins `nixpkgs` (`nixos-unstable`), `home-manager`, `den`, `flake-parts`, `import-tree`, `nix-index-database`, `blip`, `rtl8852bd-bt`, and `amethyst-mod-manager`.
- **Auto-import (`import-tree`):** Every `.nix` under `aspects/`, `hosts/`, and `users/` loads automatically; `_`-prefixed files are imported manually.
- **Den aspects (`aspects/`):** Each aspect bundles `nixos`, `user`, and `homeManager` config. Hosts include `laptop-base` (12 shared aspects in `aspects/defaults.nix`); `users/elio.nix` includes 5 user aspects.
- **Live symlinks vs rebuilds:** Files under `config/` symlink directly into `~/.config/` / `~/.gemini/` (edit live, no rebuild). Changes to `flake.nix`, `aspects/`, `hosts/`, `users/`, or `scripts/` require `nh os switch`.

## Repo Map
```text
nixos/
├── flake.nix, flake.lock, GEMINI.md
├── hosts/
│   ├── loq/   # default.nix (Umbriel NVIDIA Primary, battery, Fn+Q), _hardware-configuration.nix, _rtl8852bd-bt.nix
│   └── tuf/   # default.nix (rtw88, battery 80%, GPU PCI IDs), _hardware-configuration.nix
├── users/elio.nix              # Git identity + 5 user aspects
├── config/                     # Live-symlinked dotfiles
│   ├── cheatsheet/             # commands.toml, custom-tools.toml, tui-keys.toml
│   ├── gemini/GEMINI.md        # Global AI instructions + local_worker policy
│   ├── noctalia/               # config.toml, plugins/ (elio/laptop Luau)
│   ├── umbriel/config.toml     # Layout, 1-hand mouse hot corners, keybinds
│   ├── wezterm/wezterm.lua
│   └── nvim/init.lua
├── scripts/
│   ├── agy-pre-guard.py        # PreToolUse guardrail hook for agy
│   ├── ai.sh, aisys.py         # Unified `ai` CLI (check/inst/local/pack)
│   ├── ollama-warm.sh          # Shared RTD3-safe warm-window Ollama manager
│   ├── local-worker-mcp.py     # RTD3-safe Ollama MCP server (uses ollama-warm)
│   ├── gcm.sh                  # Conventional Commit helper (shared ollama-warm on AC, Gemini Web fallback; -w web, -l local)
│   ├── gpu-status.sh           # RTD3-safe AMD/NVIDIA status
│   ├── nvidia-drm-probe.sh     # Cold-plug HDMI/DP probe
│   ├── nvidia-unload.sh        # RTX 5060 shutdown unload fix
│   ├── display-mode.sh         # Mod+P 2-step Layout -> Signal switcher
│   ├── display-wake.sh         # Mod+Alt+P stuck DPMS recovery
│   ├── lid-handler.sh          # Clamshell lid handler
│   ├── screen-ocr.sh           # Mod+Shift+T Wayland region OCR (EN/ZH-TW/VI)
│   ├── waydroid-toggle.sh      # Mod+Alt+W on-demand Waydroid start/stop toggle
│   ├── noctalia-file-search.sh, noctalia-launcher-action.sh
│   ├── keys.py, keys.sh        # Interactive fzf cheatsheet (`Mod+/`)
│   ├── repo-check.sh           # Linters, formatters & offline flake eval
│   └── secret-scan.sh          # Shared secret regex for ai/gcm
└── aspects/                    # 18 consolidated aspects
    ├── defaults.nix            # stateVersion "26.05", HM defaults, laptop-base
    ├── system.nix              # Kernel, boot, zram, sysctl, NM/mDNS/hotspot FW, BT, socket SSH, Podman, earlyoom, PPD/UPower/logind, on-demand Waydroid
    ├── nix-daemon.nix          # Unfree, flakes, nix-ld, nh, GC, cache.nixos-cuda.org
    ├── nvidia-prime.nix        # Open driver, PRIME offload, RTD3, gpu-status, probe/unload
    ├── storage.nix             # udisks2/gvfs, Syncthing, Blip, rclone, restic
    ├── locale.nix              # Asia/Taipei, locales, fcitx5 (Bamboo/Pinyin)
    ├── desktop.nix             # Umbriel, Noctalia v5 + greeter, ddcutil, display-mode/wake, screen-ocr, waydroid-toggle, WezTerm, foot
    ├── theming.nix             # Fonts, adw-gtk3/MoreWaita, Bibata cursor
    ├── media.nix               # PipeWire (+ mic volume lock & RNNoise), mpv (+ thumbfast), yt-dlp, wiremix, playerctl
    ├── gaming.nix              # gamemode (no renice), faugus-launcher, gamescope, ludusavi, amethyst-mod-manager, mangohud
    ├── xdg.nix                 # Clean ~ dirs + default openers
    ├── zsh.nix                 # Zsh Vi-mode, minimal tmux, atuin, fzf-tab, zoxide, starship, helpers
    ├── browsers.nix            # Brave Origin (policies + flags) & hardened Firefox
    ├── cli-tools.nix           # ripgrep, fd, yazi, age, rga, scrcpy, lan-mouse, systemctl-tui, posting, gallery-dl, Python/uv/ruff/basedpyright/duckdb/visidata, keys, repo-check, linters
    ├── neovim.nix              # Neovim, Treesitter, LSPs (+ harper)
    ├── vcs.nix                 # Git (SSH signing, delta, difftastic), gh, lazygit, gcm
    ├── antigravity.nix         # agy CLI, ai CLI, ollama-cuda (no daemon), local_worker MCP, hooks
    └── gui-apps.nix            # Anki, Sioyek (xcb), JabRef, Obsidian, PDF Arranger, Foliate, Typst, Materialgram, Plexo, OnlyOffice, VS Code
```

## Daily Workflow
```bash
cd ~/workspace/nixos
git add <new-files>                 # Flakes only see tracked files
repo-check --fix --full             # Format, lint, TOML/keys/umbriel check, offline host eval
nh os build                         # Test build without changing active system
nh os switch                        # Activate and add boot entry
gcm                                 # Local Ollama commit draft on AC w/ Gemini Web fallback (-w web, -l local on battery)
```
- **Rollback:** Run `nh os switch` after reverting, or select an earlier generation in `systemd-boot`.
- **Cheatsheet:** Press `Mod+/` (or run `keys` / `cs`). `Enter` copies cmd; `Ctrl+Y` copies example.

## Key Hardware & AI Notes
- **Hybrid AMD/NVIDIA RTD3:** Desktop runs on AMD iGPU; RTX 5060 sleeps in D3cold. Use `gpu-status dgpu` (no wake) and `nvidia-offload <cmd>`.
- **`Umbriel (NVIDIA Primary)` (`loq`):** Select in greeter for external HDMI/DP (`WLR_DRM_DEVICES="$nv:$amd"`, auto-disables `eDP-1`). Falls back to standard `Umbriel` when undocked.
- **CUDA Cache, `ollama-warm` & Local AI:** `aspects/nix-daemon.nix` configures `cache.nixos-cuda.org`. `aspects/antigravity.nix` installs `pkgs.ollama-cuda` **without** enabling `services.ollama`. `scripts/ollama-warm.sh` manages a shared warm window (180 s AC / 30 s battery, `flock` inflight-safe) for `ai local` (`Mod+Alt+L` picker, Yazi `c l`, stdin/Neovim pipes), `gcm`, and `local_worker` MCP (`>4 KB` / `≥3` files). First-time rebuild can pass `--option extra-substituters "https://cache.nixos-cuda.org" --option extra-trusted-public-keys "cache.nixos-cuda.org:74DUi4Ye579gUqzH4ziL9IyiJBlDpMRn9MBN8oNan9M="`.
- **`uv` + `nix-ld`:** `UV_PYTHON_PREFERENCE=only-managed` with `nix-ld` keeps project Python isolated via `uv sync` / `uv run`.
- **Syncthing:** Configured with `dataDir = "/home/elio/documents"`. Pair devices at `http://127.0.0.1:8384` and ignore `/.obsidian/workspace*.json` in `.stignore`.
- **Umbriel 1-hand mouse:** `tiled_edge_resize = true`; hot corners `top_left` (overview), `bottom_right` (spread overview), `bottom_left` (launcher); `top_right` omitted. Overview supports close buttons and right-button pan. Wheel binds: `Mod+Wheel` focus, `Mod+Shift+Wheel` move column.
- **Waydroid:** After first switch, run `sudo waydroid init` once before `waydroid show-full-ui`.
- **HM `.backup` collisions:** If `nh os switch` warns about an existing `.backup` file clobbering, inspect and `trash-put <path>.backup`, then re-run.
