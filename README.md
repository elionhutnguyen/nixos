# Elio's NixOS Configuration (`~/workspace/nixos`)

Declarative NixOS config using **Nix Flakes**, **Den** (aspects), **`import-tree`** (auto-discovery), and **Home Manager** for AMD + NVIDIA hybrid laptops (`loq`, `tuf`) running **Umbriel** + **Noctalia v5**.

## Mental Model
- **Flakes (`flake.nix` + `flake.lock`):** Pins `nixpkgs` (`nixos-unstable`), `home-manager`, `den`, `flake-parts`, `import-tree`, `nix-index-database`, `blip`, and `rtl8852bd-bt`.
- **Auto-import (`import-tree`):** Every `.nix` under `aspects/`, `hosts/`, and `users/` loads automatically; `_`-prefixed files are imported manually.
- **Den aspects (`aspects/`):** Each aspect bundles `nixos`, `user`, and `homeManager` config. Hosts include `laptop-base` (9 shared aspects in `aspects/defaults.nix`); `users/elio.nix` includes 3 user aspects.
- **Live symlinks vs rebuilds:** Files under `config/` symlink directly into `~/.config/` / `~/.gemini/` (edit live, no rebuild). Changes to `flake.nix`, `aspects/`, `hosts/`, `users/`, or `scripts/` require `nh os switch`.

## Repo Map
```text
nixos/
├── flake.nix, flake.lock, GEMINI.md
├── hosts/
│   ├── loq/   # default.nix (battery udev, Fn+Q), _hardware-configuration.nix, _rtl8852bd-bt.nix
│   └── tuf/   # default.nix (rtw88, battery 80%, GPU PCI IDs), _hardware-configuration.nix
├── users/elio.nix              # Git identity, SSH key + 3 user aspects (dev, cli-tools, ai)
├── config/                     # Live-symlinked dotfiles
│   ├── gemini/GEMINI.md        # Global AI instructions + local_worker policy
│   ├── noctalia/               # config.toml, plugins/ (elio/laptop Luau + resume.luau)
│   ├── umbriel/config.toml     # Layout, 1-hand mouse hot corners, keybinds
│   ├── wezterm/wezterm.lua
│   └── nvim/init.lua
├── scripts/
│   ├── ai.sh                   # Unified `ai` CLI (check deep/fast/back, inst, pack)
│   ├── local-worker-mcp.py     # Standalone RTD3-safe Ollama MCP server (systemd socket-activated)
│   ├── gcm.sh                  # Conventional Commit helper (direct curl/jq to Ollama on AC, Gemini Web fallback; -w web, -l local)
│   ├── gpu-ctl.sh              # Unified RTD3-safe GPU status, DRM connector probe & shutdown unload
│   ├── start-umbriel-nvidia.sh # Umbriel NVIDIA-primary session launcher
│   ├── display-ctl.sh          # Unified display mode switcher, DPMS wake & clamshell lid handler
│   ├── screen-ocr.sh           # Mod+Alt+T Wayland region OCR (EN/ZH-TW/VI)
│   ├── noctalia-launcher.sh    # Noctalia Everything Launcher (files, open, web)
│   ├── repo-check.sh           # Linters, formatters & offline flake eval
│   ├── secret-patterns.txt     # Shared secret/token regex patterns (single source)
│   └── secret-scan.sh          # Shared secret scanner for ai/gcm (fail-closed)
└── aspects/                    # 14 files (12 aspects + defaults.nix + _mkAppImage.nix)
    ├── _mkAppImage.nix         # Shared AppImage extract/wrap helper (leshade, plexo, amethyst-mod-manager)
    ├── defaults.nix            # stateVersion "26.05", HM defaults, laptop-base (9 aspects)
    ├── system.nix              # Kernel, boot, Nix daemon/nh/GC/cuda cache, storage (udisks2/gvfs/Syncthing/Blip/rclone/restic), zram, sysctl, NM/FW, BT, SSH, Podman, earlyoom, Waydroid
    ├── nvidia-prime.nix        # Open driver, PRIME offload, RTD3, gpu-ctl (pinned sudo probe), start-umbriel-nvidia
    ├── locale.nix              # Asia/Taipei, locales, fcitx5 (Bamboo/Pinyin)
    ├── media.nix               # PipeWire (+ mic volume lock & RNNoise), mpv (+ thumbfast), yt-dlp, wiremix, playerctl
    ├── gaming.nix              # gamemode (no renice), ~/games layout + WINEPREFIX, leshade, faugus-launcher, gamescope, ludusavi, amethyst-mod-manager, mangohud
    ├── xdg.nix                 # Clean ~ dirs + default openers
    ├── desktop.nix             # Umbriel, Noctalia v5 + greeter, ddcutil, fonts/GTK/Qt/cursor, display-ctl, screen-ocr, noctalia-launcher, WezTerm
    ├── zsh.nix                 # Zsh Vi-mode, fastfetch greeting, atuin, fzf-tab, zoxide, starship, helpers
    ├── apps.nix                # Brave Origin (policies + flags), hardened Firefox, Anki, Sioyek (xcb), JabRef, Obsidian, PDF Arranger, Foliate, Typst, Materialgram, RustDesk, Plexo, OnlyOffice, VS Code
    ├── cli-tools.nix           # ripgrep, fd, btop/bat (TTY/ansi), fastfetch (RTD3-safe), yazi (+ gg ~/games), age, rga, scrcpy, lan-mouse, systemctl-tui, posting, gallery-dl, Python/uv/ruff/basedpyright/duckdb/visidata, repo-check, linters
    ├── dev.nix                 # Neovim (Treesitter, LSPs + harper), Git (SSH signing, delta), gh, lazygit, gcm
    └── ai.nix                  # agy CLI (PostToolUse format hook), ai CLI, ollama-cuda (socket-activated systemd proxy), local_worker MCP
```

## Daily Workflow
```bash
cd ~/workspace/nixos
git add <new-files>                 # Flakes only see tracked files
repo-check --fix --full             # Format, lint, TOML/umbriel check, offline host eval
nh os build                         # Test build without changing active system
nh os switch                        # Activate and add boot entry
gcm                                 # Local Ollama commit draft on AC w/ Gemini Web fallback (-w web, -l local on battery)
```
- **Rollback:** Run `nh os switch` after reverting, or select an earlier generation in `systemd-boot`.

## Key Hardware & AI Notes
- **Hybrid AMD/NVIDIA RTD3:** Desktop runs on AMD iGPU; RTX 5060 sleeps in D3cold. Use `gpu-ctl status dgpu` (no wake) and `nvidia-offload <cmd>`.
- **`Umbriel (NVIDIA Primary)` (`nvidia-prime.nix`):** Select in greeter for external HDMI/DP (`WLR_DRM_DEVICES="$nv:$amd"` via dynamic PCI vendor+class lookup, auto-disables `eDP*`). Falls back to standard `Umbriel` when undocked.
- **CUDA Cache & Socket-Activated Ollama:** `aspects/system.nix` configures `cache.nixos-cuda.org`. `aspects/ai.nix` installs `pkgs.ollama-cuda` behind `ollama-proxy.socket` (`127.0.0.1:11434`) -> `systemd-socket-proxyd --exit-idle-time=3m` -> `ollama.service` (`127.0.0.1:11435`, `StopWhenUnneeded=true`, no `WantedBy`). Idle requests never wake the dGPU; `local_status` checks `systemctl --user is-active ollama.service` without touching `:11434`.
- **`uv` + `nix-ld`:** `UV_PYTHON_PREFERENCE=only-managed` with `nix-ld` keeps project Python isolated via `uv sync` / `uv run`.
- **Syncthing:** Configured with `dataDir = "/home/elio/documents"`. Pair devices at `http://127.0.0.1:8384` and ignore `/.obsidian/workspace*.json` in `.stignore`.
- **Umbriel 1-hand mouse:** `tiled_edge_resize = true`; hot corners `top_left` (overview), `bottom_right` (spread overview), `bottom_left` (launcher); `top_right` omitted. Overview supports close buttons and right-button pan. Wheel binds: `Mod+Wheel` focus, `Mod+Shift+Wheel` move column.
- **Waydroid:** After first switch, run `sudo waydroid init` once before `waydroid show-full-ui`.
- **HM `.backup` collisions:** If `nh os switch` warns about an existing `.backup` file clobbering, inspect and `trash-put <path>.backup`, then re-run.
