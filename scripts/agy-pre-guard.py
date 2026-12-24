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
SIMPLE_WRAPPERS = {"command", "builtin", "exec", "nohup", "setsid", "time", "nice", "timeout", "stdbuf"}  # fmt: skip
WRAPPER_VALUE_FLAGS = {
    "exec": {"-a"},
    "time": {"-f", "--format", "-o", "--output"},
    "nice": {"-n", "--adjustment"},
    "timeout": {"-k", "--kill-after", "-s", "--signal"},
    "stdbuf": {"-i", "--input", "-o", "--output", "-e", "--error"},
}  # fmt: skip
ENV_SIMPLE_FLAGS = {"-", "-i", "-0", "-v", "--ignore-environment", "--null", "--debug"}
VALUE_FLAGS = {
    "git": {"-C", "-c", "--git-dir", "--work-tree", "--namespace", "--config-env"},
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
GIT_WRITE_SUBCMDS = {
    "add", "am", "apply", "bisect", "checkout", "cherry-pick", "clean", "commit",
    "config", "fetch", "merge", "mv", "notes", "pull", "push", "rebase", "remote",
    "reset", "restore", "revert", "rm", "stash", "submodule", "switch", "tag", "worktree",
}  # fmt: skip
GIT_BRANCH_RO_FLAGS = {
    "-a", "--all", "-r", "--remotes", "-v", "-vv", "--verbose", "-l", "--list",
    "--show-current", "--color", "--no-color", "--column", "--no-column",
    "--abbrev", "--no-abbrev", "--merged", "--no-merged", "--contains",
    "--no-contains", "--sort", "--format",
}  # fmt: skip
HARD_DENY_PROGS = {"rm", "unlink", "shred", "sudo", "nix-env", "nix-collect-garbage"}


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


def strip_quoted_strings(cmdline):
    out, i, n, quote = [], 0, len(cmdline), None
    while i < n:
        ch = cmdline[i]
        if quote == "'":
            if ch == "'":
                quote = None
        elif quote == '"':
            if ch == "\\" and i + 1 < n:
                i += 1
            elif ch == '"':
                quote = None
        elif ch == "\\" and i + 1 < n:
            i += 1
        elif ch in ("'", '"'):
            quote = ch
        else:
            out.append(ch)
        i += 1
    return "".join(out)


def strip_wrappers(seg):
    idx, n = 0, len(seg)
    while idx < n:
        tok = seg[idx]
        if VAR_ASSIGN_RE.match(tok):
            idx += 1
            continue
        base = os.path.basename(tok)
        if base == "env":
            idx += 1
            while idx < n:
                t = seg[idx]
                if t in {"-S", "--split-string"} or t.startswith(
                    ("--split-string=", "-S")
                ):
                    return None, "Confirm env -S / --split-string command"
                if VAR_ASSIGN_RE.match(t) or t in ENV_SIMPLE_FLAGS:
                    idx += 1
                elif t in {"-u", "--unset", "-C", "--chdir"}:
                    idx += 2
                elif t.startswith(("--unset=", "--chdir=", "-u", "-C")):
                    idx += 1
                elif t == "--":
                    idx += 1
                    break
                elif t.startswith("-"):
                    return None, f"Confirm env with unrecognized flag: {t}"
                else:
                    break
            continue
        if base in SIMPLE_WRAPPERS:
            vflags = WRAPPER_VALUE_FLAGS.get(base, set())
            idx += 1
            while idx < n:
                t = seg[idx]
                if t == "--":
                    idx += 1
                    break
                if t in vflags:
                    idx += 2
                elif t.startswith("-"):
                    idx += 1
                else:
                    break
            if base == "timeout" and idx < n and not seg[idx].startswith("-"):
                idx += 1
            continue
        break
    return idx, None


def positional_args(prog, rest):
    vflags, pos, i, after_dd = VALUE_FLAGS.get(prog, set()), [], 0, False
    while i < len(rest):
        tok = rest[i]
        if not after_dd:
            if tok == "--":
                after_dd = True
                i += 1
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
    unquoted = strip_quoted_strings(cmdline)
    for syntax in ("<<<", "<(", ">(", "(", ")", "{", "}"):
        if syntax in unquoted:
            ask_reason = (
                ask_reason or f"Confirm shell grouping/redirection syntax: {syntax}"
            )
            break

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

        idx, wrapper_ask = strip_wrappers(seg)
        if wrapper_ask:
            ask_reason = ask_reason or wrapper_ask
            continue
        if idx is None or idx >= len(seg):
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

        if prog in {"ionice", "chrt", "strace", "ltrace"}:
            ask_reason = ask_reason or f"Confirm wrapper execution: {prog}"
        elif prog in {"sh", "bash", "zsh", "dash", "fish"}:
            ask_reason = ask_reason or f"Confirm nested shell execution: {prog}"
        elif prog in {"eval", "xargs"}:
            ask_reason = ask_reason or f"Confirm indirect shell execution: {prog}"
        elif prog in {"nh", "nixos-rebuild", "rclone"}:
            ask_reason = ask_reason or f"Confirm system/sync command: {prog}"
        elif prog == "find" and any(
            t in {"-delete", "-exec", "-execdir"} for t in rest
        ):
            ask_reason = ask_reason or "Confirm potentially mutating find command"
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
        elif prog == "git":
            git_vflags, sub_idx, gi, after_dd = VALUE_FLAGS["git"], None, 0, False
            while gi < len(rest):
                gtok = rest[gi]
                if not after_dd:
                    if gtok == "--":
                        after_dd, gi = True, gi + 1
                        continue
                    if gtok in {"-c", "--config-env"} or gtok.startswith(
                        ("--config-env=", "-c")
                    ):
                        ask_reason = (
                            ask_reason
                            or "Confirm git config override (-c/--config-env)"
                        )
                        gi += 2 if gtok in {"-c", "--config-env"} else 1
                        continue
                    if gtok in git_vflags:
                        gi += 2
                        continue
                    if gtok.startswith("-") and gtok != "-":
                        gi += 1
                        continue
                sub_idx = gi
                break
            if pos[:1] and pos[0] in GIT_WRITE_SUBCMDS:
                ask_reason = ask_reason or f"Confirm git {pos[0]}"
            elif pos[:1] == ["branch"]:
                if len(pos) != 1:
                    ask_reason = ask_reason or "Confirm mutating git branch"
                elif sub_idx is not None:
                    for btok in rest[sub_idx + 1 :]:
                        if btok == "--":
                            break
                        if (
                            btok.startswith("-")
                            and btok != "-"
                            and btok.split("=", 1)[0] not in GIT_BRANCH_RO_FLAGS
                        ):
                            ask_reason = (
                                ask_reason
                                or f"Confirm mutating git branch flag: {btok}"
                            )
                            break
        elif prog == "gh" and (
            pos[:2] in (["repo", "delete"], ["pr", "merge"])
            or pos[:1] in (["release"], ["api"])
        ):
            ask_reason = ask_reason or f"Confirm gh {' '.join(pos[:2])}"
        elif prog == "uv" and pos[:1] in (["sync"], ["add"], ["run"]):
            ask_reason = ask_reason or f"Confirm uv {pos[0]}"
        elif prog == "nix":
            for i, tok in enumerate(rest):
                key = (
                    rest[i + 1]
                    if tok == "--option" and i + 1 < len(rest)
                    else tok.split("=", 1)[1]
                    if tok.startswith("--option=")
                    else None
                )
                if key in SENSITIVE_NIX_OPTIONS:
                    ask_reason = ask_reason or f"Confirm sensitive nix --option: {key}"
            contradictory = sorted(CONTRADICTORY_NIX_FLAGS & set(rest))
            if pos[:2] == ["flake", "check"]:
                if contradictory:
                    ask_reason = (
                        ask_reason
                        or f"Confirm nix flake check with contradictory flags: {' '.join(contradictory)}"
                    )
                elif not ("--no-build" in rest and REQUIRED_NIX_FLAGS <= set(rest)):
                    missing = sorted((REQUIRED_NIX_FLAGS | {"--no-build"}) - set(rest))
                    ask_reason = (
                        ask_reason
                        or f"Confirm nix flake check missing required flags: {' '.join(missing)}"
                    )
            elif pos[:1] in (["build"], ["run"], ["develop"], ["shell"]) or pos[:2] in (
                ["flake", "update"],
                ["flake", "lock"],
            ):
                subcmd = " ".join(pos[:2]) if pos[:1] == ["flake"] else pos[0]
                ask_reason = ask_reason or f"Confirm mutating/build nix {subcmd}"
            elif pos[:1] == ["eval"] or pos[:2] in (
                ["flake", "show"],
                ["flake", "metadata"],
            ):
                subcmd = " ".join(pos[:2]) if pos[:1] == ["flake"] else pos[0]
                if contradictory:
                    ask_reason = (
                        ask_reason
                        or f"Confirm nix {subcmd} with contradictory flags: {' '.join(contradictory)}"
                    )
                else:
                    missing = sorted(REQUIRED_NIX_FLAGS - set(rest))
                    if missing:
                        ask_reason = (
                            ask_reason
                            or f"Confirm nix {subcmd} missing required flags: {' '.join(missing)}"
                        )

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
