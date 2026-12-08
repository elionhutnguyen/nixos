import pathlib
import re
import tomllib

REPO = pathlib.Path.home() / "workspace" / "nixos"
CHEATSHEET_DIRS = [
    pathlib.Path.home() / ".config" / "cheatsheet",
    REPO / "config" / "cheatsheet",
]
TOML_ORDER = [
    "commands.toml",
    "custom-tools.toml",
    "official-tools.toml",
    "tui-keys.toml",
]

COLORS = {
    "Nix": "\033[1;34m",
    "Git": "\033[1;32m",
    "Python": "\033[1;33m",
    "Data": "\033[1;36m",
    "Files": "\033[1;35m",
    "AI": "\033[1;31m",
    "Research": "\033[1;36m",
    "System": "\033[1;37m",
    "Custom": "\033[1;95m",
    "Tools": "\033[1;96m",
    "Niri": "\033[1;34m",
    "Hyprland": "\033[1;34m",
    "Neovim": "\033[1;32m",
    "Yazi": "\033[1;33m",
    "Zsh": "\033[1;35m",
    "tmux": "\033[1;36m",
    "LazyGit": "\033[1;32m",
    "Sioyek": "\033[1;34m",
    "Satty": "\033[1;33m",
    "VisiData": "\033[1;36m",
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


def parse_niri():
    path = REPO / "config" / "niri" / "config.kdl"
    if not path.is_file():
        return []
    rows = []
    in_binds = False
    depth = 0
    source = "~/workspace/nixos/config/niri/config.kdl"
    for raw in path.read_text(encoding="utf-8").splitlines():
        stripped = raw.strip()
        if not stripped or stripped.startswith("//"):
            continue
        if not in_binds:
            if re.match(r"^binds\s*\{", stripped):
                in_binds = True
                depth = stripped.count("{") - stripped.count("}")
            continue
        if depth == 1 and stripped == "}":
            break
        m = re.match(r"^([A-Za-z0-9_+]+)\s+(.*?)\{(.*)\}\s*$", stripped)
        if m:
            key, attrs = m.group(1), m.group(2)
            action = re.sub(r"\s+", " ", m.group(3).strip().rstrip(";").strip())
            title_m = re.search(r'hotkey-overlay-title="([^"]+)"', attrs)
            desc = title_m.group(1) if title_m else action
            rows.append(("Niri", key, desc, action or key, source))
        depth += stripped.count("{") - stripped.count("}")
        if depth <= 0:
            break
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


def parse_hyprland():
    path = REPO / "config" / "hypr" / "hyprland.lua"
    if not path.is_file():
        return []
    text = path.read_text(encoding="utf-8")
    rows = []
    source = "~/workspace/nixos/config/hypr/hyprland.lua"
    for body in extract_balanced_calls(text, "hl.bind"):
        key_m = re.match(
            r'\s*(?:"([^"]+)"\s*\.\.\s*i|"([^"]+)")\s*,(.*)$',
            body,
            re.DOTALL,
        )
        if not key_m:
            continue
        if key_m.group(1) is not None:
            key = f"{key_m.group(1)}1..9"
        else:
            key = key_m.group(2)

        rest = key_m.group(3)
        desc_m = re.search(
            r'\bdescription\s*=\s*(?:"([^"]+)"\s*\.\.\s*i|"([^"]+)")',
            rest,
        )
        if desc_m:
            desc = (
                f"{desc_m.group(1)}1..9"
                if desc_m.group(1) is not None
                else desc_m.group(2)
            )
        else:
            desc = key

        lb_calls = extract_balanced_calls(rest, "layout_bind")
        exec_m = re.search(
            r'hl\.dsp\.exec_cmd\(\s*(?:\[\[(.*?)\]\]|"([^"]+)")\s*\)',
            rest,
            re.DOTALL,
        )
        dsp_m = re.search(r"(hl\.dsp\.[A-Za-z0-9_.]+\([^)]*\))", rest, re.DOTALL)
        if lb_calls:
            lb_body = lb_calls[0]
            parts = []
            for m in re.finditer(
                r"\b([A-Za-z0-9_]+)\s*=\s*(hl\.dsp\.[A-Za-z0-9_.]+)\(",
                lb_body,
            ):
                layout_name, dsp_name = m.group(1), m.group(2)
                sub_calls = extract_balanced_calls(lb_body[m.start(2) :], dsp_name)
                if not sub_calls:
                    continue
                raw_args = sub_calls[0].strip()
                if dsp_name == "hl.dsp.layout":
                    str_m = re.match(
                        r'^(?:\[\[(.*?)\]\]|"([^"]+)")$', raw_args, re.DOTALL
                    )
                    val = (
                        (
                            str_m.group(1)
                            if str_m.group(1) is not None
                            else str_m.group(2)
                        )
                        if str_m
                        else raw_args
                    )
                elif dsp_name == "hl.dsp.exec_cmd":
                    str_m = re.match(
                        r'^(?:\[\[(.*?)\]\]|"([^"]+)")$', raw_args, re.DOTALL
                    )
                    val = (
                        (
                            str_m.group(1)
                            if str_m.group(1) is not None
                            else str_m.group(2)
                        )
                        if str_m
                        else f"{dsp_name}({raw_args})"
                    )
                else:
                    val = f"{dsp_name}({clean(raw_args)})"
                parts.append(f"{layout_name}: {clean(val)}")
            action = " | ".join(parts) if parts else desc
        elif exec_m:
            action = exec_m.group(1) if exec_m.group(1) is not None else exec_m.group(2)
        elif dsp_m:
            action = clean(dsp_m.group(1))
        else:
            action = desc

        rows.append(("Hyprland", key, desc, clean(action) or key, source))
    return rows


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
    add_rows(parse_niri())
    add_rows(parse_hyprland())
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
