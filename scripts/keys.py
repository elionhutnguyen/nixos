import pathlib
import re
import tomllib


def _detect_repo():
    cwd = pathlib.Path.cwd()
    if (cwd / "config" / "umbriel" / "config.toml").is_file():
        return cwd
    return pathlib.Path.home() / "workspace" / "nixos"


REPO = _detect_repo()
CHEATSHEET_DIRS = [
    REPO / "config" / "cheatsheet",
    pathlib.Path.home() / ".config" / "cheatsheet",
]
TOML_ORDER = [
    "commands.toml",
    "custom-tools.toml",
    "tui-keys.toml",
]

COLORS = {
    "Nix": "\033[1;34m",
    "Git": "\033[1;32m",
    "Files": "\033[1;35m",
    "AI": "\033[1;31m",
    "System": "\033[1;37m",
    "Custom": "\033[1;95m",
    "Umbriel": "\033[1;34m",
    "Neovim": "\033[1;32m",
    "Yazi": "\033[1;33m",
    "Zsh": "\033[1;35m",
    "tmux": "\033[1;36m",
    "LazyGit": "\033[1;32m",
    "Sioyek": "\033[1;34m",
    "Noctalia": "\033[1;33m",
    "VisiData": "\033[1;36m",
    "WezTerm": "\033[1;34m",
    "fcitx5": "\033[1;33m",
}
RESET = "\033[0m"
BOLD = "\033[1m"


def clean(value):
    return re.sub(r"[\t\r\n]+", " ", str(value)).strip()


def load_toml_entries():
    cheatsheet_dir = next(
        (d for d in CHEATSHEET_DIRS if d.is_dir() and any(d.glob("*.toml"))),
        None,
    )
    if cheatsheet_dir is None:
        return [], set()

    ordered_files = [
        cheatsheet_dir / name
        for name in TOML_ORDER
        if (cheatsheet_dir / name).is_file()
    ]
    extra_files = sorted(
        p for p in cheatsheet_dir.glob("*.toml") if p.name not in TOML_ORDER
    )

    rows = []
    toml_cmds = set()
    for toml_path in [*ordered_files, *extra_files]:
        data = tomllib.loads(toml_path.read_text(encoding="utf-8"))
        for item in data.get("entry", []):
            cat = clean(item.get("cat", "General"))
            cmd = clean(item.get("cmd", ""))
            desc = clean(item.get("desc", ""))
            example = clean(item.get("example", "")) or cmd
            tip = clean(item.get("tip", "")) or str(toml_path)
            if not cmd:
                continue
            toml_cmds.add(cmd)
            rows.append((cat, cmd, desc, example, tip))
    return rows, toml_cmds


def _format_umbriel_key(chord):
    key_map = {
        "Slash": "/",
        "Space": "Space",
        "Grave": "`",
        "Minus": "-",
        "Equal": "=",
        "BracketLeft": "[",
        "BracketRight": "]",
        "Return": "Enter",
        "Comma": ",",
        "Period": ".",
        "BackSpace": "Backspace",
        "BackSlash": "\\",
        "Escape": "Esc",
        "Print": "Print",
    }
    parts = [p.strip() for p in chord.split("+") if p.strip()]
    if parts:
        parts[-1] = key_map.get(parts[-1], parts[-1])
    return "+".join(parts)


def _extract_umbriel_comments(raw_text):
    comments = {}
    in_keybinds = False
    for line in raw_text.splitlines():
        stripped = line.strip()
        if stripped.startswith("["):
            in_keybinds = stripped == "[keybinds]"
            continue
        if not in_keybinds or not stripped or stripped.startswith("#"):
            continue
        m = re.match(r'^"([^"]+)"\s*=\s*(?:"[^"]*"|\{[^}]*\})\s*#\s*(.+)$', stripped)
        if m:
            comments[m.group(1)] = m.group(2).strip()
    return comments


def parse_umbriel():
    path = REPO / "config" / "umbriel" / "config.toml"
    if not path.is_file():
        return []
    raw_text = path.read_text(encoding="utf-8")
    data = tomllib.loads(raw_text)
    keybinds = data.get("keybinds", {})
    comments = _extract_umbriel_comments(raw_text)

    ws_groups = {}
    for chord, action_val in keybinds.items():
        action = (
            action_val
            if isinstance(action_val, str)
            else str(action_val.get("action", ""))
        )
        if not action:
            continue
        parts = action.split(None, 1)
        verb = parts[0]
        arg = parts[1].strip() if len(parts) > 1 else ""
        if verb in {"workspace-switch", "window-move-to-workspace"}:
            m_ws = re.match(r"^(--index\s+)?(\d+)$", arg)
            if m_ws:
                mods = "+".join(chord.split("+")[:-1])
                group_key = (mods, verb)
                entry = ws_groups.setdefault(
                    group_key, {"indices": set(), "has_index_flag": False}
                )
                entry["indices"].add(int(m_ws.group(2)))
                if m_ws.group(1):
                    entry["has_index_flag"] = True

    def _format_ws_span(indices):
        ordered = sorted(indices)
        if len(ordered) == 1:
            return str(ordered[0])
        if ordered == list(range(ordered[0], ordered[-1] + 1)):
            return f"{ordered[0]}..{ordered[-1]}"
        return ",".join(str(i) for i in ordered)

    rows = []
    seen_ws_groups = set()
    source = "~/workspace/nixos/config/umbriel/config.toml"

    for chord, action_val in keybinds.items():
        action = (
            action_val
            if isinstance(action_val, str)
            else str(action_val.get("action", ""))
        )
        if not action:
            continue
        parts = action.split(None, 1)
        verb = parts[0]
        arg = parts[1].strip() if len(parts) > 1 else ""

        if verb in {"workspace-switch", "window-move-to-workspace"} and re.match(
            r"^(?:--index\s+)?\d+$", arg
        ):
            mods = "+".join(chord.split("+")[:-1])
            group_key = (mods, verb)
            if group_key in seen_ws_groups:
                continue
            seen_ws_groups.add(group_key)
            group = ws_groups[group_key]
            span = _format_ws_span(group["indices"])
            combo = _format_umbriel_key(f"{mods}+{span}" if mods else span)
            desc_map = {
                "workspace-switch": f"Switch to workspace {span}",
                "window-move-to-workspace": f"Move window to workspace {span}",
            }
            example = (
                f"{verb} --index {span}"
                if group["has_index_flag"]
                else f"{verb} {span}"
            )
            rows.append(("Umbriel", combo, desc_map[verb], example, source))
            continue

        combo = _format_umbriel_key(chord)
        example = arg if verb == "spawn" and arg else action
        desc = comments.get(chord, example)
        rows.append(("Umbriel", combo, desc, example or combo, source))
    return rows


def extract_balanced_calls(text, fn_name):
    calls = []
    pattern = re.compile(rf"\b{re.escape(fn_name)}\(")
    pos = 0
    while True:
        m = pattern.search(text, pos)
        if not m:
            break
        start = m.end()
        depth = 1
        i = start
        in_str = None
        escaped = False
        while i < len(text) and depth > 0:
            ch = text[i]
            if in_str:
                if escaped:
                    escaped = False
                elif ch == "\\":
                    escaped = True
                elif ch == in_str:
                    in_str = None
            else:
                if text[i : i + 2] == "[[":
                    end_long = text.find("]]", i + 2)
                    if end_long != -1:
                        i = end_long + 2
                        continue
                if ch in ('"', "'"):
                    in_str = ch
                elif ch == "(":
                    depth += 1
                elif ch == ")":
                    depth -= 1
            i += 1
        if depth == 0:
            calls.append(text[start : i - 1])
        pos = i
    return calls


def parse_nvim():
    path = REPO / "config" / "nvim" / "init.lua"
    if not path.is_file():
        return []
    text = path.read_text(encoding="utf-8")
    rows = []
    source = "~/workspace/nixos/config/nvim/init.lua"
    for body in extract_balanced_calls(text, "map"):
        m_key = re.match(r'\s*(?:"[^"]+"|\{[^}]+\})\s*,\s*"([^"]+)"', body, re.DOTALL)
        m_desc = re.search(r'\bdesc\s*=\s*"([^"]+)"', body)
        if m_key and m_desc:
            key = m_key.group(1).replace("<leader>", "<Space>")
            rows.append(("Neovim", key, m_desc.group(1), key, source))
    for body in extract_balanced_calls(text, "bmap"):
        m = re.match(r'\s*"([^"]+)"\s*,\s*[^,]+,\s*"([^"]+)"', body, re.DOTALL)
        if m:
            key = m.group(1).replace("<leader>", "<Space>")
            rows.append(("Neovim", key, f"LSP: {m.group(2)}", key, source))
    return rows


def extract_delimited_block(text, start_idx, open_ch, close_ch):
    depth = 0
    in_str = False
    escaped = False
    i = start_idx
    while i < len(text):
        ch = text[i]
        if in_str:
            if escaped:
                escaped = False
            elif ch == "\\":
                escaped = True
            elif ch == '"':
                in_str = False
        else:
            if ch == '"':
                in_str = True
            elif ch == open_ch:
                depth += 1
            elif ch == close_ch:
                depth -= 1
                if depth == 0:
                    return text[start_idx + 1 : i]
        i += 1
    return ""


def parse_yazi():
    path = REPO / "aspects" / "cli-tools.nix"
    if not path.is_file():
        return []
    text = path.read_text(encoding="utf-8")
    m = re.search(r"prepend_keymap\s*=\s*\[", text)
    if not m:
        return []
    block = extract_delimited_block(text, m.end() - 1, "[", "]")
    rows = []
    source = "~/workspace/nixos/aspects/cli-tools.nix"
    i = 0
    while i < len(block):
        idx = block.find("{", i)
        if idx == -1:
            break
        item = extract_delimited_block(block, idx, "{", "}")
        if not item:
            break
        on_m = re.search(r'\bon\s*=\s*(?:\[\s*([^\]]+)\s*\]|"([^"]+)")', item)
        desc_m = re.search(r'\bdesc\s*=\s*"([^"]+)"', item)
        run_m = re.search(r'\brun\s*=\s*(?:\[\s*([^\]]+)\s*\]|"([^"]+)")', item)
        if on_m and desc_m:
            if on_m.group(1) is not None:
                key = " ".join(re.findall(r'"([^"]+)"', on_m.group(1)))
            else:
                key = on_m.group(2)
            example = key
            if run_m:
                if run_m.group(1) is not None:
                    example = " ; ".join(re.findall(r'"([^"]+)"', run_m.group(1)))
                else:
                    example = run_m.group(2)
                example = re.sub(
                    r"shell\s+--\s+\$\{copyUri\}", "yazi-copy-uri", example
                )
            rows.append(("Yazi", key, desc_m.group(1), example, source))
        i = idx + len(item) + 2
    return rows


def parse_zsh_aliases(toml_cmds):
    path = REPO / "aspects" / "zsh.nix"
    if not path.is_file():
        return []
    text = path.read_text(encoding="utf-8")
    m = re.search(r"shellAliases\s*=\s*\{", text)
    if not m:
        return []
    block = extract_delimited_block(text, m.end() - 1, "{", "}")
    rows = []
    source = "~/workspace/nixos/aspects/zsh.nix"
    for line in block.splitlines():
        am = re.match(r'^\s*([A-Za-z0-9_-]+)\s*=\s*"([^"]+)";', line)
        if am:
            alias_name, alias_val = am.group(1), am.group(2)
            if alias_name in toml_cmds:
                continue
            rows.append(("Zsh", alias_name, f"Alias: {alias_val}", alias_val, source))
    return rows


def collect_rows():
    rows = []
    seen = set()

    def add_rows(items):
        for cat, cmd, desc, example, tip in items:
            cat_c = clean(cat)
            cmd_c = clean(cmd)
            desc_c = clean(desc)
            ex_c = clean(example) or cmd_c
            tip_c = clean(tip)
            pair = (cat_c, cmd_c)
            if not cmd_c or pair in seen:
                continue
            seen.add(pair)
            rows.append((cat_c, cmd_c, desc_c, ex_c, tip_c))

    toml_rows, toml_cmds = load_toml_entries()
    add_rows(toml_rows)
    add_rows(parse_umbriel())
    add_rows(parse_nvim())
    add_rows(parse_yazi())
    add_rows(parse_zsh_aliases(toml_cmds))
    return rows


def main():
    rows = collect_rows()
    if not rows:
        return
    for cat, cmd, desc, example, tip in rows:
        color = COLORS.get(cat, "\033[1;37m")
        cat_col = f"[{cat}]".ljust(10)
        key_disp = cmd if len(cmd) <= 26 else cmd[:25] + "…"
        key_col = key_disp.ljust(26)
        display = f"{color}{cat_col}{RESET} │ {BOLD}{key_col}{RESET} │ {desc}"
        print(f"{display}\t{cmd}\t{example}\t{tip}\t{cat}\t{desc}")


if __name__ == "__main__":
    main()
