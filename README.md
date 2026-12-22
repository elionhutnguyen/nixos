# Elio's NixOS Configuration (`~/workspace/nixos`)

A declarative, reproducible NixOS configuration built on **Nix Flakes**, **Den** (aspect-oriented composition), **`import-tree`** (automatic file discovery), and **Home Manager**, structured for multi-host reuse (currently targeting both the ASUS TUF `tuf` and Lenovo LOQ `loq` AMD + NVIDIA hybrid laptops) running **Umbriel** + **Noctalia v5**.

---

## 1. Plain-English Mental Model (How This Repo Works)

If you are new to NixOS, you only need four concepts to navigate everything here:

1. **Declarative System (`flake.nix` + `flake.lock`):**
   - Instead of running `apt install` and losing track of tweaks, your entire OS, desktop, apps, and terminal settings are described in `.nix` text files.
   - `flake.lock` pins exact versions of `nixpkgs` (`nixos-unstable`), `home-manager`, `nix-index-database`, `den`, `flake-parts`, `import-tree`, `blip`, and `rtl8852bd-bt` so rebuilds behave predictably.
2. **Automatic File Loading (`import-tree`):**
   - `flake.nix` automatically imports every `.nix` file inside `aspects/`, `hosts/`, and `users/`.
   - Files starting with `_` (like `hosts/tuf/_hardware-configuration.nix`) are skipped by `import-tree` and imported manually where needed.
3. **Feature-Based Aspects (`den`):**
   - Each file in `aspects/` groups **one topic** (for example `desktop.nix`, `media.nix`, `zsh.nix`) in a single place—combining system-level NixOS rules (`nixos = ...`), user account rules (`user = ...`), and personal app configs (`homeManager = ...`).
   - `hosts/tuf/default.nix` and `hosts/loq/default.nix` include the shared `laptop-base` aspect (14 host aspects defined in `aspects/defaults.nix`) plus host-specific hardware quirks; `users/elio.nix` selects personal workspace aspects (8 user aspects).
4. **Live-Reloaded Configs (`mkOutOfStoreSymlink`) vs. Rebuilt Configs:**
   - **No rebuild needed (instant/app-reload):** `config/umbriel/config.toml`, `config/noctalia/config.toml`, `config/noctalia/plugins/` (loaded directly via `[[plugins.source]]`), `config/wezterm/wezterm.lua`, `config/nvim/init.lua`, `config/cheatsheet/*.toml`, and `config/gemini/GEMINI.md` are symlinked straight into `~/.config/` and `~/.gemini/` (or read directly from the repo by Noctalia). Edit and save them directly.
   - **Rebuild needed (`nh os switch`):** Any change inside `flake.nix`, `aspects/`, `hosts/`, `users/`, or `scripts/`.

---

## 2. Repository Map

```text
nixos/
├── flake.nix                         # Entry point: 8 flake inputs + auto-import of aspects/, hosts/, users/
├── flake.lock                        # Pinned commits for reproducible builds
├── README.md                         # This guide
├── GEMINI.md                         # Project-level AI rules for ~/workspace/nixos
├── hosts/
│   ├── loq/
│   │   ├── default.nix               # Host entity: Lenovo LOQ 15AHP11 `Umbriel (NVIDIA Primary)` session, battery conservation, Fn+Q sync, GPU PCI IDs & `laptop-base`
│   │   ├── _hardware-configuration.nix # Auto-generated disk UUIDs & AMD microcode for `loq`
│   │   └── _rtl8852bd-bt.nix         # Patched `btrtl` module & `rtl8852bd_eco4.bin` firmware for `loq`
│   └── tuf/
│       ├── default.nix               # Host entity: ASUS TUF module/Wi-Fi/battery quirks, GPU PCI IDs, greeter scale, user `elio` & `laptop-base`
│       └── _hardware-configuration.nix # Auto-generated disk UUIDs (/, /boot, /home/data, swap) & AMD microcode
├── users/
│   └── elio.nix                      # User entity: Git identity (`elionhutnguyen`) + 8 user aspects
├── config/                           # Live-symlinked dotfiles (changes apply without NixOS rebuild)
│   ├── cheatsheet/                   # Live-editable catalogs -> ~/.config/cheatsheet
│   │   ├── commands.toml             # Repo- & host-specific CLI workflows (Nix, Git, rclone, AI, System)
│   │   ├── custom-tools.toml         # Custom scripts & Zsh helpers (`ai`, `gpu-status`, `keys`, `gcm`, etc.)
│   │   └── tui-keys.toml             # TUI & shell keybindings (tmux, LazyGit, Yazi, Sioyek, Noctalia, VisiData, Zsh, WezTerm, fcitx5)
│   ├── gemini/GEMINI.md              # Global AI system instructions -> ~/.gemini/GEMINI.md
│   ├── noctalia/                     # Noctalia v5 shell config & local Luau plugins
│   │   ├── config.toml               # Noctalia shell, Catppuccin dark theme + Control Center shortcuts, bar, weather, lockscreen -> ~/.config/noctalia/config.toml
│   │   └── plugins/                  # Local Luau plugin (`elio/laptop`: iGPU/dGPU/Layout/Display) loaded via [[plugins.source]]
│   ├── umbriel/config.toml           # Umbriel compositor layout, scratchpads, tabs, rules & keybinds -> ~/.config/umbriel/config.toml
│   ├── wezterm/wezterm.lua           # Keyboard-first WezTerm (OpenGL, Wayland, IME, CopyMode/scrollback-in-nvim via footclient) -> ~/.config/wezterm/wezterm.lua
│   └── nvim/init.lua                 # Neovim plugins, LSPs, Telescope & formatters -> ~/.config/nvim
├── scripts/
│   ├── agy-pre-guard.py              # PreToolUse guardrail hook for `agy` (sensitive paths, wrappers, nix/uv/git rules)
│   ├── ai.sh                         # Unified `ai` CLI (`check`, `inst`, `pack`) wrapped in `aspects/antigravity.nix`
│   ├── aisys.py                      # Instruction compiler for `ai inst`
│   ├── bongocat-watch.sh             # Dynamic `evtest` keyboard watcher for Noctalia Bongo Cat
│   ├── display-mode.sh               # 2-step Umbriel Layout -> Signal switcher (`Mod+P`)
│   ├── display-wake.sh               # Cold-plug HDMI/DP probe & stuck DPMS output recovery (`Mod+Alt+P`)
│   ├── gcm.sh                        # Standalone Gemini Web Conventional Commit helper (`gcm`)
│   ├── gpu-status.sh                 # Safe AMD iGPU / NVIDIA dGPU telemetry (no RTD3 wake)
│   ├── keys.py                       # Cheatsheet aggregator for `keys` / `cs` (`fzf` TSV emitter)
│   ├── keys.sh                       # Cached `fzf` cheatsheet launcher (`keys` / `cs`)
│   ├── lid-handler.sh                # Clamshell-aware Umbriel lid close/open handler
│   ├── noctalia-file-search.sh       # Everything Launcher `/f` file provider
│   ├── noctalia-launcher-action.sh   # Everything Launcher open/web action dispatcher
│   ├── nvidia-drm-probe.sh           # RTD3-safe NVIDIA HDMI/DP connector probe
│   ├── nvidia-unload.sh              # Clean NVIDIA module unload on shutdown (RTX 5060 poweroff hang fix)
│   ├── repo-check.sh                 # Zero-pollution formatter, linter & offline flake evaluator
│   └── secret-scan.sh                # Shared secret-detection helper for `ai` and `gcm`
└── aspects/                          # 23 modular building blocks (auto-discovered by import-tree)
    ├── defaults.nix                  # Baseline stateVersion ("26.05"), Home Manager integration, Den batteries & shared `laptop-base` host aspect
    ├── system.nix                    # Kernel, systemd-boot (10 gens), sysctl hardening (`rp_filter = 2` for multi-interface combining), zram (50% zstd), tmpfs /tmp, NetworkManager, 10.42.0.0/24 hotspot + initial DHCP discovery firewall, Bluetooth, DNS, Avahi mDNS (`.local`), key-only OpenSSH, earlyoom, fstrim, fwupd, journald caps & ananicy-cpp
    ├── nix-daemon.nix                # Unfree packages, flakes, nixpkgs registry, nix-ld, nh helper, weekly GC & min/max-free GC guardrails
    ├── nvidia-prime.nix              # NVIDIA open driver, PRIME offload, VA-API, RTD3 power management, `gpu-status`, `nvidia-drm-probe` (udev + NOPASSWD sudo) & `nvidia-unload-on-shutdown`
    ├── power-management.nix          # Power profiles, UPower & lid-switch logind policy (host-specific battery threshold lives in `hosts/tuf/default.nix`)
    ├── storage.nix                   # USB/removable auto-mounting (udisks2/gvfs/udiskie), Syncthing (Obsidian sync, `--no-default-folder`), Blip file sharing (manual launch, autostart disabled), rclone, and /home/data permissions
    ├── locale.nix                    # Asia/Taipei timezone, `tzupdate`, en_GB/ja_JP/zh_TW locales & fcitx5 (VN/CN)
    ├── desktop.nix                   # Umbriel compositor, Noctalia v5 shell, Noctalia Greeter (`passwordlessSyncUsers`), `ddcutil`/`i2c` monitor brightness, `evtest` + `input` group + BT keyboard udev symlink (for Bongo Cat), Everything Launcher helpers (`noctalia-file-search`, `noctalia-launcher-action`), 2-step `display-mode` (`Mod+P`, `safe-1080p`/`sdr`/`hdr`), `display-wake` (`Mod+Alt+P` + screen-off `resume_command`), `lid-handler` (clamshell-aware), dconf, keyring, WezTerm & `foot --server` (transient popups)
    ├── waydroid.nix                  # Waydroid Android container (waydroid-nftables) for mobile apps such as LINE
    ├── theming.nix                   # Fonts (Inter, JetBrainsMono Nerd Font + Noto/CJK, `rgb` subpixel), adw-gtk3/MoreWaita GTK & Bibata-Modern-Classic cursor
    ├── media.nix                     # PipeWire audio (+ `90-block-source-volume` mic volume lock), rtkit, mpv (Wayland + uosc + sponsorblock), wiremix, playerctl/playerctld & ffmpeg
    ├── gaming.nix                    # gamemode (enableRenice = false), faugus-launcher, gamescope, steam-run & mangohud (Shift_R+F12)
    ├── zsh.nix                       # Zsh (native Vi-mode + text objects/surround, 24h compinit cache), minimal plugin-free tmux, atuin (`Ctrl+R`), fzf-tab, nix-index/comma, tealdeer, zoxide, starship, `tm`/`ns`/`lg`/`cs`/`gpatch`
    ├── cli-tools.nix                 # ripgrep, fd, btop, glow, yazi (media previews + `c a`/`c A` `ai pack` + `c c` `ai check add` + Noctalia annotate), cached `keys`, `repo-check`, `repomix`, `xh`, `tokei`, rsync, trash-cli, nix-search-tv, formatters/linters & HW diagnostics
    ├── neovim.nix                    # Neovim (`vi`/`vim`/`vimdiff` aliases), 21 Treesitter grammars, render-markdown.nvim & Nix/Lua/Bash/Markdown/TOML/YAML/JSON LSPs
    ├── vcs.nix                       # Git (SSH commit signing, delta diffs, zdiff3), SSH agent, GitHub CLI (`gh`), `lazygit` (`delta` + `Ctrl+G` `gcm`) & standalone `gcm` (Gemini Web)
    ├── python.nix                    # Python 3, uv, ruff, basedpyright, sqlite, duckdb, visidata & `UV_PYTHON_PREFERENCE=only-managed`
    ├── research.nix                  # Sioyek PDF reader (XWayland-wrapped for Qt6+NVIDIA, `F8` toggles Catppuccin Mocha dark reading), JabRef reference manager, Obsidian notes & Typst typesetting
    ├── antigravity.nix               # Google Antigravity CLI (`agy`, `agentMode = "accept-edits"`, Vim mode, terminal colorScheme, usage indicators), `ai` CLI wrapper (`scripts/ai.sh` + `scripts/aisys.py`), live `GEMINI.md`, hooks (`hooks.json` -> `scripts/agy-pre-guard.py`), MCP (`nixos`, `context7`), sandbox & permissions
    ├── brave.nix                     # Brave Origin with Wayland IME/WebRTC/V8-optimizer flags & managed enterprise `policies.json` (hardening + Vimium C + Obsidian Web Clipper)
    ├── firefox.nix                   # Hardened secondary Firefox (Brave default search, DoH, HTTPS-Only, strict tracking protection, AI/telemetry disabled, Vimium C, uBlock Origin & Obsidian Web Clipper)
    ├── gui-apps.nix                  # Anki, Materialgram, Plexo, OnlyOffice & VS Code
    └── xdg.nix                       # Keeps `~` clean (lowercase `documents`/`downloads`/`pictures`/`videos`/`gdsync` + Brave Origin & `nvim-wezterm`/`yazi-wezterm` default openers)
```

---

## 3. Daily Commands (Step-by-Step)

Because `aspects/nix-daemon.nix` enables **`nh`** and points it to `/home/elio/workspace/nixos`, you do not need long `sudo nixos-rebuild` commands.

### Safe Update Workflow (Recommended Every Time)
Always test-compile before switching your live desktop:

```bash
# 1. Enter your NixOS folder
cd ~/workspace/nixos

# 2. If you created any NEW tracked file (.nix, scripts/keys.py, etc.), stage it so Nix Flakes can see it
git add aspects/<new-file>.nix scripts/<new-script>

# 3. If you added a NEW input to flake.nix, lock only the new input first
nix flake lock

# 4. Optional: zero-pollution static checks before building (`repo-check --fix` auto-formats first; `repo-check --full` also evals all hosts offline)
repo-check --full

# 5. Test-build WITHOUT modifying your running system or boot menu
nh os build

# 6. If step 5 succeeds, apply the build AND add a new boot entry (asks for sudo password)
nh os switch

# 7. Optional: commit your verified config changes directly with an AI-drafted message
git add -A
gcm
```

### Other Useful `nh` & Flake Commands

| Command | What It Does | When to Use It |
| :--- | :--- | :--- |
| `nh os build` | Compiles configuration only | Safe check before switching |
| `nh os switch` | Compiles, activates now, and sets as default boot entry | Normal updates after editing `.nix` files |
| `nh os test` | Compiles and activates now, **without** adding a boot entry | Testing risky changes (rebooting reverts them) |
| `nh os boot` | Compiles and sets for **next reboot** only | Kernel/NVIDIA driver updates before a clean restart |
| `nix flake lock` | Locks newly added `flake.nix` inputs without upgrading existing ones | Right after adding a new input to `flake.nix` |
| `nix flake check` | Validates flake structure and checks | Sanity check before committing or updating |
| `nix flake update` | Updates `flake.lock` to latest upstream commits | Periodic upgrades (always run `nh os build` afterward!) |
| `nh clean all` | Manually deletes old generations/unused store paths | Freeing extra disk space (auto-runs weekly keeping 5 gens / 7d) |

### How to Roll Back If Anything Breaks
1. **If you can still open a terminal:** Undo your bad edit (or `git checkout -- <file>`) and run `nh os switch`.
2. **If your desktop won't boot:** Restart the laptop, pick an earlier **NixOS Generation** in the `systemd-boot` menu at startup, log in normally, and fix the config.

---

## 4. Cheatsheet

- **Live interactive search (`Mod + /`, `keys`, or `cs`):** Opens a floating `fzf` cheatsheet with a preview pane combining live-parsed Umbriel/Neovim/Yazi/Zsh configs and `config/cheatsheet/*.toml` (`Enter` copies the command/key; `Ctrl+Y` copies the runnable example).

---

## 5. Hardware, Apps & Development Workflows

### Hybrid GPU, Power & Home Directory Hygiene
- **Default GPU mode:** Desktop apps render on the integrated AMD GPU to save battery, while NVIDIA PRIME offload + `finegrained` RTD3 power management (`aspects/nvidia-prime.nix`) automatically puts the discrete GPU to sleep when idle. Check status safely without waking the dGPU via `gpu-status igpu` / `gpu-status dgpu`. `nvidia-drm-probe` (udev-triggered on `power_supply`/`drm` changes + NOPASSWD sudo for `wheel`) briefly wakes RTD3 to re-detect cold-plugged HDMI/DP displays, and `nvidia-unload-on-shutdown` unloads `nvidia_*` before poweroff to prevent RTX 5060 `nv_pci_shutdown` hangs.
- **Lag-free HDMI/DP session on `loq` (`hosts/loq/default.nix`):** Select **`Umbriel (NVIDIA Primary)`** in the Noctalia Greeter when using external HDMI or DisplayPort so the RTX 5060 renders first while AMD stays secondary (`WLR_DRM_DEVICES="$nv:$amd"`)—letting Umbriel hold DRM master on `eDP-1` and automatically run `wlr-randr --output eDP-1 --off` (no backlight glow, no sudo blanking script). Safely falls back to standard `start-umbriel` if no external HDMI/DP display is connected; keep standard **`Umbriel`** as the default for AMD iGPU and battery life.
- **Run a heavy app on the NVIDIA GPU:**
  ```bash
  nvidia-offload <command>
  ```
- **Battery protection:** Charging automatically stops at **80%** on `tuf` (`hosts/tuf/default.nix`) and via `loq-battery-conservation` (`Long_Life`) on `loq` (`hosts/loq/default.nix`).
- **Lenovo `loq` RTL8852BD Bluetooth (`hosts/loq/_rtl8852bd-bt.nix`):** Declaratively builds the patched `btrtl` kernel module and extracts `rtl8852bd_eco4.bin` firmware from the Lenovo driver package.
- **XDG Home Cleanup (`aspects/xdg.nix`):** Only lowercase `documents`, `downloads`, `pictures`, `videos`, and `gdsync` (for `rclone bisync ~/gdsync gehrman:sync`) live directly in `~` (ensured via `systemd.user.tmpfiles.rules`); `Desktop`, `Music`, `Templates`, and `Public` are routed to `~/.local/share/xdg-unused`, and dev tool caches/configs (`cargo`, `rustup`, `go`, `npm`, `node`, `gnupg`, `docker`, `dotnet`, NVIDIA/CUDA shader caches) are steered into `~/.config`, `~/.local/share`, `~/.local/state`, and `~/.cache`.

### Python, Data & Academic Research Workflows (`uv`, `visidata`, `research.nix`)
- **`nix-ld` + `uv` (Python projects):** `aspects/nix-daemon.nix` enables **`nix-ld`**, and `aspects/python.nix` sets `UV_PYTHON_PREFERENCE=only-managed` so `uv`'s managed Python resolves shared libraries via `nix-ld` without polluting global `LD_LIBRARY_PATH`—allowing precompiled Python wheels (like `numpy`, `scipy`, `pandas`, `opencv-python-headless`) to run seamlessly on NixOS. Inside project repos like `~/workspace/<project>`, use **`uv`** instead of modifying global NixOS packages:
  ```bash
  cd ~/workspace/<project>
  uv sync              # Creates/updates isolated .venv from pyproject.toml & uv.lock
  uv run pytest -v     # Runs tests inside that environment
  ```
- **Data Inspection & SQL (`aspects/python.nix`):**
  ```bash
  vd dataset.csv       # Interactive terminal spreadsheet (supports CSV, TSV, JSON, Parquet, SQLite)
  duckdb               # Fast in-process SQL analytics over CSV/Parquet files
  sqlite3 app.db       # Lightweight SQLite CLI
  ```
- **Academic Reading & Writing (`aspects/research.nix`):**
  - `sioyek paper.pdf` — Fast, keyboard-driven academic PDF reader, wrapped with `QT_QPA_PLATFORM=xcb` (including its `.desktop` file) to avoid Qt6 Wayland+NVIDIA `QEGLPlatformContext: 3009` crashes (Vim keys: `j`/`k` scroll, `/` search, `F8` toggles Catppuccin Mocha dark reading while keeping true-color PDFs by default, `q` quit).
  - `jabref` — BibTeX/BibLaTeX reference manager (launch from terminal or `Mod + D` launcher; pairs cleanly with Typst).
  - `typst watch report.typ` — Live-compiles `.typ` manuscripts/CVs to PDF whenever you save.
- Neovim automatically activates `basedpyright` and `ruff` LSPs whenever those binaries are in your `PATH` (provided globally by `aspects/python.nix` or inside a `nix develop` shell).

### Obsidian Sync (Syncthing) & Web Clipper
- **Free Linux + Android sync (`aspects/storage.nix`):** Syncthing runs declaratively with `dataDir = "/home/elio/documents"` and `--no-default-folder` (so it won't create `~/Sync`), with default sync ports open on the firewall.
- **First-time setup:** Open **`http://127.0.0.1:8384`**, pair `loq`, `tuf`, and your phone (**Syncthing-Fork** on Android), and add your Obsidian vault folder.
- **Avoid desktop/phone layout clashes:** Create a `.stignore` file inside your vault containing:
  ```text
  /.obsidian/workspace.json
  /.obsidian/workspace-mobile.json
  ```
- **Web Clipper:** **Obsidian Web Clipper** is auto-installed via managed policies in both **Brave Origin** (`aspects/brave.nix`) and **Firefox** (`aspects/firefox.nix`).

### Browsers, Networking, Wi-Fi Hotspot & LAN File Sharing
- **Browsers (`aspects/brave.nix`, `aspects/xdg.nix`, `aspects/firefox.nix`):**
  - **Brave Origin** (`brave-origin.desktop`) is the default XDG web browser, configured with `--disable-accelerated-video-encode --disable-features=WebRtcAllowInputVolumeAdjustment --enable-wayland-ime --wayland-text-input-version=3 --enable-features=BlockV8OptimizerOnUnfamiliarSites` and a managed enterprise `policies.json` (background mode off, automatic Cloudflare DoH, forced balanced HTTPS-Only, telemetry/autofill/password-manager/notifications/suggestions/predictions off, download prompt on, plus forced **Vimium C** + **Obsidian Web Clipper**).
  - **Firefox** is kept as a hardened secondary browser with enterprise policies: Brave as default search engine, strict tracking protection, HTTPS-Only, DNS-over-HTTPS (Cloudflare), Post-Quantum key agreement, telemetry/AI disabled, force-installed **Vimium C** + **uBlock Origin** + **Obsidian Web Clipper**, and automatic cache + form-data cleanup on shutdown (history, cookies, and sessions are preserved).
- **Headphone Mic Volume Lock (`aspects/media.nix`, `aspects/brave.nix`):** PipeWire loads `90-block-source-volume` to prevent browsers, Electron apps, and WebRTC calls from automatically changing your microphone volume (paired with `--disable-features=WebRtcAllowInputVolumeAdjustment` in Brave).
- **Wi-Fi Hotspot & Ethernet Sharing Ready (`aspects/system.nix`):** Firewall ports **53 (TCP/UDP)** and **67 (UDP)** are opened **only** for the NetworkManager sharing subnet (`10.42.0.0/24`), plus initial DHCP discovery (`0.0.0.0:68 -> 255.255.255.255:67/udp`), so public Wi-Fi stays locked down while hotspot and shared-Ethernet clients get DNS + DHCP.
- **Privacy-Respecting DNS (`aspects/system.nix`):** `systemd-resolved` uses **Cloudflare (`1.1.1.1`)** and **Quad9 (`9.9.9.9`)** as fallback resolvers with opportunistic DNS-over-TLS (`MulticastDNS = "no"` to avoid conflicting with Avahi).
- **Key-Only OpenSSH & Avahi mDNS (`aspects/system.nix`):** Passwordless key-only SSH (`ssh loq.local` / `ssh tuf.local`) with `.local` mDNS discovery over Wi-Fi, Ethernet, or hotspot.
- **Blip (`aspects/storage.nix`):** Installed system-wide (`inputs.blip.nixosModules.default`, `programs.blip.enable = true`, XDG autostart disabled for manual launch) for fast LAN/cross-device file transfers.
- **Display Mode, Wake & Live HDR/Refresh (`aspects/desktop.nix`, `Mod+P` / `Mod+Alt+P`):** `display-mode` provides a 2-step Layout → Signal picker (`extend`, `external`, `mirror`, `laptop`, plus `keep`, `safe-1080p`, `sdr`, `hdr` auto-selecting Hz & bit depth from `umbriel outputs` for DP vs HDMI) and auto-probes cold-plugged HDMI/DP via `nvidia-drm-probe` when no external display is initially listed. `display-wake` probes cold-plugged outputs and recovers stuck external displays after DPMS/screen-off via Noctalia's `resume_command` or `Mod+Alt+P`.
- **Downloads (`aspects/gui-apps.nix`, `aspects/system.nix`):** `plexo` (AppImage v1.0.0 wrapped via `appimageTools.wrapType2`) provides multi-network Ethernet + Phone 5G Hotspot download combining (paired with `net.ipv4.conf.*.rp_filter = 2` in `aspects/system.nix`) and browser cookie extension support.
- **Gaming (`aspects/gaming.nix`):** Enables `programs.gamemode` (`enableRenice = false`, `renice = 0`, `ioprio = "off"`, `inhibit_screensaver = 1`, `park_cores = "no"`, `pin_cores = "no"`) so `ananicy-cpp` owns process/IO priorities, alongside `faugus-launcher`, `gamescope`, `steam-run`, and `mangohud` (`Shift_R+F12` toggle).

### Adding or Removing Software
- **Run a CLI tool once (zero config change):**
  ```bash
  , htop                   # Instant one-shot run via comma + nix-index-database
  nix shell nixpkgs#htop   # Opens a temporary subshell containing the package (uses your locked nixpkgs)
  ```
- **Add a permanent package:** Place it in the matching aspect file, then run `nh os build && nh os switch`:
  - `aspects/gui-apps.nix` — General desktop GUI apps
  - `aspects/cli-tools.nix` — Terminal utilities, Nix linters & hardware diagnostics
  - `aspects/gaming.nix` — Gaming launchers & runtimes
  - `aspects/research.nix` — Academic PDF/reference/typesetting tools
  - `aspects/python.nix` — Global Python/SQL/data CLI tools
- **Add a new aspect file:** Create `aspects/<topic>.nix` defining `den.aspects.<topic> = { ... };`, include it in `aspects/defaults.nix` (`laptop-base`, all hosts), `hosts/<host>/default.nix` (one host), or `users/elio.nix` (user-only), stage the new file with `git add aspects/<topic>.nix` (Git-tracked flakes only see tracked files!), and run `nh os build && nh os switch`.

---

## 6. First-Time Setup & Machine-Specific Gotchas

1. **Git SSH Commit Signing & GitHub Push Rewrite (`aspects/vcs.nix`):**
   - `signByDefault = true` signs every commit using `~/.ssh/id_ed25519.pub`, and `pushInsteadOf` automatically rewrites `https://github.com/` pushes to `git@github.com:`.
   - On a fresh machine, make sure your SSH key exists and is added to GitHub before committing/pushing (`ssh-keygen -t ed25519 -C "elio.nhutnguyen@gmail.com"`).
2. **Hardware File Is Machine-Locked (`hosts/tuf/_hardware-configuration.nix`):**
   - Partition UUIDs (`/`, `/boot`, `/home/data`, swap) and GPU PCI bus IDs (`PCI:1:0:0`, `PCI:5:0:0` in `hosts/tuf/default.nix`) are specific to `tuf`. Do not copy `_hardware-configuration.nix` to another computer without regenerating it (`nixos-generate-config`).
3. **Antigravity (`agy`) Authentication, Rules, Hooks & MCP (`aspects/antigravity.nix`):**
   - Uses `mutableSettings = true` so your Google AI Pro OAuth session can persist inside `~/.gemini/antigravity-cli/settings.json` while keeping Global `GEMINI.md` (`config/gemini/GEMINI.md` -> `~/.gemini/GEMINI.md`) live-symlinked (paired with per-project `GEMINI.md` files like `./GEMINI.md`).
   - Enables desktop notifications, grouped conversation picker, `nvim` editor, Vim editor mode (`vimInsertFirst = true`), `colorScheme = "terminal"`, `usageIndicators = [ "context" "quota" "reset" ]`, `verbosity = "medium"`, `useG1Credits = false`, `runningLightSpeed = "off"`, `copyOnSelect = false`, and terminal cursor, plus declarative lifecycle hooks (`~/.gemini/config/hooks.json` guarding sensitive files on `read/write/edit` and dangerous `run_command` subcommands on `PreToolUse`, and `cwd`-aware auto-formatting for `.nix`/`.py`/`.lua`/`.sh` on `PostToolUse`) and MCP servers (`nixos` via `uvx mcp-nixos`, `context7`).
   - Tool permissions (`allow`/`deny`/`ask`), `agentMode = "accept-edits"`, and terminal sandboxing are managed declaratively in `aspects/antigravity.nix`: strictly read-only system paths, `/tmp` writes, read-only Nix inspection (`nix eval`, `nix flake show`, `nix flake metadata`), and static linters/formatters are allowed; system builds/switches/updates (`nh`, `nixos-rebuild`, `nix build`/`run`/`develop`/`shell`, `nix flake check`/`update`/`lock`) and `PreToolUse` hooks (`uv sync`/`add`/`run`, `nix eval`/`flake show`/`flake metadata` without `--offline`, `--no-write-lock-file`, `--no-update-lock-file`, and `--no-allow-import-from-derivation`) prompt via `ask`; imperative/global pollution (`nix-env`, `nix profile`, `nix-collect-garbage`, `uv tool install`, `uv pip`) and sensitive paths (using **absolute paths** like `/home/data` so the sandbox initializes cleanly) are denied.
   - **`ai check` (`Mod+Alt+A/E/R`), `ai pack` & `gcm`:** `ai pack` includes docs & cheatsheets by default (pass `-c`/`--code` to apply `.aiignore` for codebase-only packing). Supports multi-source staging (`ai check add` / `Mod+Alt+A` / `c c` in Yazi), edit-first target picking (`ai check edit` on `Mod+Alt+E` via `footclient`), and reply reconciliation (`ai check back` on `Mod+Alt+R`). `ai check deep` runs `agy --sandbox` with `AGY_OPUS_MODEL` (`claude-opus-5-5-medium`) + `AGY_EFFORT="medium"`, using `~/.config/ai/env` (`chmod 600`, guarded against `agy` reads) if present (`agy models` lists available model IDs). `gcm` uses **Gemini Web** (zero Antigravity quota): it secret-scans and copies the staged-diff prompt to your clipboard, opens `$GCM_URL` (`https://gemini.google.com/app` by default, overridable via `~/.config/ai/env`), and reads Gemini's reply from the clipboard (`-n`/`--no-open`, `-c`/`--copy`, `-a`/`--apply`, `-y`/`--yes`).
4. **Input Methods (`fcitx5`):**
   - Configured in `aspects/locale.nix` with `fcitx5-bamboo` (Vietnamese) and `fcitx5-chinese-addons` (Traditional/Simplified Chinese), auto-started via systemd XDG autostart under Umbriel (`Ctrl+Alt+E` / `V` / `C` switch directly between English / Bamboo / Pinyin). `fcitx5/profile` and `fcitx5/conf/*.conf` are declaratively managed by `aspects/locale.nix`; run `fcitx5-configtool` only to adjust writable `~/.config/fcitx5/config` global hotkeys/behavior.
5. **Umbriel Layouts (`Mod+Alt+Space`), Noctalia Greeter Wallpaper & Waydroid First-Time Init:**
   - Inside Umbriel, default layout is `scrolling` (`new_becomes_master = false` for `master`), horizontal focus wraps around via `Mod+H`/`L` and `Mod+Left`/`Right` (`window-focus-previous`/`window-focus-next`), `Mod+Shift+Q` force-kills the focused app (`window-kill`), Obsidian (`^(obsidian|md\.obsidian\.Obsidian)$`) binds to the `notes` scratchpad (`Mod+M`), workspaces are `Mod+1..3`, `Mod+Shift+Enter` promotes the focused window/column to first, and `Mod+Alt+Space` cycles active layouts (`scrolling`, `dwindle`, `master`, `stacking`); run `umbriel config validate` to syntax-check `config.toml`.
   - Noctalia v5 (`config/noctalia/config.toml`) uses the Catppuccin dark theme (`mode = "dark"`, `shell_mode = "dark"`) with 1-click `dark_mode` and `nightlight` Control Center shortcuts (replacing DND) and nightlight disabled by default (`5000 K` manual preset to avoid evening HDR gaming gamma interference), fixed Taoyuan coordinates (`auto_locate = false`, `25.05`, `121.38`), wallpaper lockscreen (`blurred_desktop = false`), built-in `umbriel`/`gtk3`/`gtk4` color templates, native `sysmon` (`cpu_temp`/`ram`) + animated top-bar cats (`noctalia/bongocat` via `bongocat-watch` + `input` group + `/dev/input/by-id/bt-*-event-kbd` and `dotnetrob/cat` replacing the CPU text widget) + local `elio/laptop` Luau plugin (`igpu`/`dgpu`/`layout`/`display`) in `config/noctalia/plugins/` (loaded via `[[plugins.source]]` alongside `official`/`community` git sources), Everything Launcher providers (`/f` via `noctalia-file-search` + `~/.config/noctalia/file-ignore`, `/g`, `/nix`, `/cmd`), native `[wallpaper.automation]` daily rotation from `~/pictures/wallpapers`, built-in Polkit agent & weather widget, and `[shell.greeter_sync] auto_sync = true` paired with `services.displayManager.noctalia-greeter.passwordlessSyncUsers = [ "elio" ]` in `aspects/desktop.nix` so desktop theme & wallpaper changes sync automatically to the greeter.
   - After your first `nh os switch` with `aspects/waydroid.nix`, run `sudo waydroid init` once before launching `waydroid show-full-ui`.
6. **Home Manager `.backup` File Collisions (`aspects/defaults.nix`):**
   - `home-manager.backupFileExtension = "backup"` safely renames existing unmanaged dotfiles to `<file>.backup` instead of aborting on first switch.
   - If a later `nh os switch` ever errors with *"Existing file '...backup' would be clobbered"*, inspect that `.backup` file, move or trash it (`trash-put <path>.backup`), and re-run `nh os switch`.
