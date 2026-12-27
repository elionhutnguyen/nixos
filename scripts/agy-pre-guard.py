import fnmatch
import json
import os
import re
import shlex
import sys

HOME_DIR = os.path.expanduser("~")
SENSITIVE_DIRS = tuple(
    os.path.join(HOME_DIR, *p)
    for p in (
        (".ssh",),
        (".config", "ai"),
        (".config", "docker"),
        (".config", "gh"),
        (".config", "npm"),
        (".config", "rclone"),
        (".config", "syncthing"),
        (".local", "share", "gnupg"),
        (".local", "share", "keyrings"),
    )
)
SENSITIVE_PATTERNS = (
    ".env", ".env.*", "*.key", "*.pem", "id_ed25519*", "id_rsa*",
    "rclone.conf", ".netrc", "npmrc", ".npmrc", ".git-credentials",
    "*.kdbx", "*.p12", "*.pfx",
)  # fmt: skip
SENSITIVE_NIX_OPTIONS = {
    "impure", "allow-import-from-derivation", "sandbox", "substituters", "extra-substituters",
}  # fmt: skip
SEPARATORS = {";", "&&", "||", "|", "&", "\n"}
VAR_ASSIGN_RE = re.compile(r"^[A-Za-z_][A-Za-z0-9_]*=")
VALUE_FLAGS = {
    "uv": {"--directory", "--project", "--config-file", "--cache-dir", "--python"},
    "gh": {"-R", "--repo", "--hostname"},
    "nix": {
        "--arg", "--argstr", "--override-input", "-I", "--inputs-from", "--eval-store",
        "--store", "--extra-experimental-features", "--experimental-features",
        "--log-format", "--profile", "-o", "--out-link",
    },
}  # fmt: skip
REQUIRED_NIX_FLAGS = {
    "--offline", "--no-write-lock-file", "--no-update-lock-file", "--no-allow-import-from-derivation",
}  # fmt: skip
CONTRADICTORY_NIX_FLAGS = {
    "--allow-import-from-derivation", "--write-lock-file", "--update-lock-file", "--no-offline", "--refresh",
}  # fmt: skip
HARD_DENY_PROGS = {"rm", "unlink", "shred", "sudo", "nix-env", "nix-collect-garbage"}
WRAPPER_ASK_PROGS = {
    "env", "command", "builtin", "exec", "nohup", "setsid", "time", "nice",
    "timeout", "stdbuf", "ionice", "chrt", "strace", "ltrace",
    "sh", "bash", "zsh", "dash", "fish", "eval", "xargs",
}  # fmt: skip


def emit(decision, reason=None):
    payload = {"decision": decision, **({"reason": reason} if reason else {})}
    sys.stdout.write(json.dumps(payload) + "\n")


def is_sensitive_path(path, cwd=""):
    if not path:
        return None
    expanded = os.path.expanduser(
        path.replace("${HOME}", HOME_DIR).replace("$HOME", HOME_DIR)
    )
    if cwd and not os.path.isabs(expanded):
        expanded = os.path.join(cwd, expanded)
    for candidate in (os.path.normpath(expanded), os.path.realpath(expanded)):
        base = os.path.basename(candidate)
        for sdir in SENSITIVE_DIRS:
            norm = os.path.normpath(sdir)
            if candidate == norm or candidate.startswith(norm + os.sep):
                return candidate
        if candidate == "ai/env" or candidate.endswith("/ai/env"):
            return candidate
        if candidate == "gh/hosts.yml" or candidate.endswith("/gh/hosts.yml"):
            return candidate
        if base and any(fnmatch.fnmatch(base, pat) for pat in SENSITIVE_PATTERNS):
            return base
    return None


def positional_args(prog, rest):
    vflags, pos, i, after_dd = VALUE_FLAGS.get(prog, set()), [], 0, False
    while i < len(rest):
        tok = rest[i]
        if not after_dd:
            if tok == "--":
                after_dd, i = True, i + 1
                continue
            if prog == "nix" and tok == "--option":
                i += 3
                continue
            if tok in vflags:
                i += 2
                continue
            if tok.startswith("-") and tok != "-":
                i += 1
                continue
        pos.append(tok)
        i += 1
    return pos


def check_nix(rest, pos):
    for i, tok in enumerate(rest):
        key = (
            rest[i + 1]
            if tok == "--option" and i + 1 < len(rest)
            else tok.split("=", 1)[1]
            if tok.startswith("--option=")
            else None
        )
        if key in SENSITIVE_NIX_OPTIONS:
            return f"Confirm sensitive nix --option: {key}"
    rest_set = set(rest)
    contradictory = sorted(CONTRADICTORY_NIX_FLAGS & rest_set)
    if pos[:2] == ["flake", "check"]:
        if contradictory:
            return f"Confirm nix flake check with contradictory flags: {' '.join(contradictory)}"
        missing = sorted((REQUIRED_NIX_FLAGS | {"--no-build"}) - rest_set)
        if missing:
            return (
                f"Confirm nix flake check missing required flags: {' '.join(missing)}"
            )
    elif pos[:1] in (["build"], ["run"], ["develop"], ["shell"]) or pos[:2] in (
        ["flake", "update"],
        ["flake", "lock"],
    ):
        subcmd = " ".join(pos[:2]) if pos[:1] == ["flake"] else pos[0]
        return f"Confirm mutating/build nix {subcmd}"
    elif pos[:1] == ["eval"] or pos[:2] in (["flake", "show"], ["flake", "metadata"]):
        subcmd = " ".join(pos[:2]) if pos[:1] == ["flake"] else pos[0]
        if contradictory:
            return f"Confirm nix {subcmd} with contradictory flags: {' '.join(contradictory)}"
        missing = sorted(REQUIRED_NIX_FLAGS - rest_set)
        if missing:
            return f"Confirm nix {subcmd} missing required flags: {' '.join(missing)}"
    return None


def check_command(cmdline, cwd=""):
    try:
        lexer = shlex.shlex(cmdline, posix=True, punctuation_chars=";&|\n")
        lexer.whitespace, lexer.commenters, lexer.whitespace_split = " \t\r", "", True
        tokens = list(lexer)
    except ValueError:
        return "force_ask", "Could not safely parse shell command"

    segments, cur = [], []
    for tok in tokens:
        if tok in SEPARATORS:
            if cur:
                segments.append(cur)
                cur = []
        else:
            cur.append(tok)
    if cur:
        segments.append(cur)

    ask_reason = None
    if "$(" in cmdline or "`" in cmdline:
        ask_reason = "Confirm nested shell command substitution"

    for seg in segments:
        for tok in seg:
            for part in re.split(r"[<>]+", tok):
                if not part:
                    continue
                for candidate in (
                    (part, part.split("=", 1)[1]) if "=" in part else (part,)
                ):
                    matched = is_sensitive_path(candidate, cwd=cwd)
                    if matched:
                        return (
                            "deny",
                            f"Blocked run_command accessing sensitive file: {matched}",
                        )

        idx = 0
        while idx < len(seg) and VAR_ASSIGN_RE.match(seg[idx]):
            idx += 1
        if idx >= len(seg):
            continue
        prog, rest = os.path.basename(seg[idx]), seg[idx + 1 :]
        pos = positional_args(prog, rest)

        if prog in HARD_DENY_PROGS:
            return "deny", f"Blocked dangerous/imperative command: {prog}"
        if prog == "nix" and "--impure" in rest:
            return "deny", "Blocked --impure flag in nix command"
        if prog == "nix" and pos[:1] == ["profile"]:
            return "deny", "Blocked imperative nix profile command"
        if prog == "uv" and (pos[:1] == ["pip"] or pos[:2] == ["tool", "install"]):
            return (
                "deny",
                f"Blocked global/imperative uv command: uv {' '.join(pos[:2])}",
            )
        if prog == "gh" and pos[:2] == ["auth", "token"]:
            return "deny", "Blocked gh auth token exposure"

        if prog in WRAPPER_ASK_PROGS:
            ask_reason = ask_reason or f"Confirm wrapper/shell execution: {prog}"
        elif prog == "fd" and any(
            t in {"-x", "-X", "--exec", "--exec-batch"}
            or t.startswith(("--exec=", "--exec-batch="))
            for t in rest
        ):
            ask_reason = ask_reason or "Confirm command execution via fd"
        elif prog == "rg" and any(
            t in {"--pre", "--pre-glob"} or t.startswith(("--pre=", "--pre-glob="))
            for t in rest
        ):
            ask_reason = (
                ask_reason or "Confirm rg preprocessor execution (--pre/--pre-glob)"
            )
        elif prog == "nix":
            ask_reason = ask_reason or check_nix(rest, pos)

    return ("force_ask", ask_reason) if ask_reason else ("allow", None)


def main():
    try:
        raw = sys.stdin.read()
        data = json.loads(raw) if raw.strip() else {}
    except (json.JSONDecodeError, ValueError):
        emit("force_ask", "Hook failed to parse JSON payload")
        return

    tool = data.get("toolCall") or {}
    name, args = tool.get("name") or "", tool.get("args") or {}
    cwd = str(data.get("cwd") or (data.get("workspacePaths") or [""])[0] or "")

    if name in {"read_file", "write_file", "edit_file"}:
        matched = is_sensitive_path(
            str(args.get("Path") or args.get("path") or ""), cwd=cwd
        )
        emit(
            "deny" if matched else "allow",
            f"Blocked {name} on sensitive file: {matched}" if matched else None,
        )
        return
    if name == "run_command":
        emit(
            *check_command(
                str(args.get("CommandLine") or args.get("commandLine") or ""), cwd=cwd
            )
        )
        return
    emit("allow")


if __name__ == "__main__":
    main()
