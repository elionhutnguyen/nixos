import fnmatch
import json
import os
import re
import shlex
import sys

HOME_DIR = os.path.expanduser("~")
SENSITIVE_DIRS = (
    "/home/data",
    os.path.join(HOME_DIR, ".ssh"),
    os.path.join(HOME_DIR, ".config", "ai"),
    os.path.join(HOME_DIR, ".config", "docker"),
    os.path.join(HOME_DIR, ".config", "gh"),
    os.path.join(HOME_DIR, ".config", "npm"),
    os.path.join(HOME_DIR, ".config", "rclone"),
    os.path.join(HOME_DIR, ".config", "syncthing"),
    os.path.join(HOME_DIR, ".local", "share", "gnupg"),
    os.path.join(HOME_DIR, ".local", "share", "keyrings"),
)
SENSITIVE_PATTERNS = (
    ".env",
    ".env.*",
    "*.key",
    "*.pem",
    "id_ed25519*",
    "id_rsa*",
    "rclone.conf",
    ".netrc",
    "npmrc",
    ".npmrc",
    ".git-credentials",
    "*.kdbx",
    "*.p12",
    "*.pfx",
)
SENSITIVE_NIX_OPTIONS = {
    "impure",
    "allow-import-from-derivation",
    "sandbox",
    "substituters",
    "extra-substituters",
}
SEPARATORS = {";", "&&", "||", "|", "&", "\n"}
VAR_ASSIGN_RE = re.compile(r"^[A-Za-z_][A-Za-z0-9_]*=")
VALUE_FLAGS = {
    "git": {"-C", "-c", "--git-dir", "--work-tree", "--namespace", "--config-env"},
    "uv": {"--directory", "--project", "--config-file", "--cache-dir", "--python"},
    "gh": {"-R", "--repo", "--hostname"},
    "nix": {
        "--arg",
        "--argstr",
        "--override-input",
        "-I",
        "--inputs-from",
        "--eval-store",
        "--store",
        "--extra-experimental-features",
        "--experimental-features",
        "--log-format",
        "--profile",
        "-o",
        "--out-link",
    },
}
TWO_VALUE_FLAGS = {
    "nix": {"--option"},
}
REQUIRED_NIX_FLAGS = {
    "--offline",
    "--no-write-lock-file",
    "--no-update-lock-file",
    "--no-allow-import-from-derivation",
}
GIT_WRITE_SUBCMDS = {
    "add",
    "am",
    "apply",
    "bisect",
    "checkout",
    "cherry-pick",
    "clean",
    "commit",
    "config",
    "fetch",
    "merge",
    "mv",
    "notes",
    "pull",
    "push",
    "rebase",
    "remote",
    "reset",
    "restore",
    "revert",
    "rm",
    "stash",
    "submodule",
    "switch",
    "tag",
    "worktree",
}
GIT_BRANCH_RO_FLAGS = {
    "-a",
    "--all",
    "-r",
    "--remotes",
    "-v",
    "-vv",
    "--verbose",
    "-l",
    "--list",
    "--show-current",
    "--color",
    "--no-color",
    "--column",
    "--no-column",
    "--abbrev",
    "--no-abbrev",
    "--merged",
    "--no-merged",
    "--contains",
    "--no-contains",
    "--sort",
    "--format",
}


def emit(decision, reason=None):
    payload = {"decision": decision}
    if reason:
        payload["reason"] = reason
    sys.stdout.write(json.dumps(payload) + "\n")


def is_sensitive_path(path):
    """Return the matched sensitive path/basename if path is guarded, else None."""
    if not path:
        return None
    expanded = os.path.expanduser(
        path.replace("${HOME}", HOME_DIR).replace("$HOME", HOME_DIR)
    )
    for candidate in (os.path.normpath(expanded), os.path.realpath(expanded)):
        base = os.path.basename(candidate)
        for sdir in SENSITIVE_DIRS:
            norm_sdir = os.path.normpath(sdir)
            if candidate == norm_sdir or candidate.startswith(norm_sdir + os.sep):
                return candidate
        if candidate.endswith("/ai/env") or candidate == "ai/env":
            return candidate
        if candidate.endswith("/gh/hosts.yml") or candidate == "gh/hosts.yml":
            return candidate
        if base and any(fnmatch.fnmatch(base, pat) for pat in SENSITIVE_PATTERNS):
            return base
    return None


def strip_wrappers(seg):
    idx = 0
    n = len(seg)
    while idx < n:
        tok = seg[idx]
        if VAR_ASSIGN_RE.match(tok):
            idx += 1
            continue
        base = os.path.basename(tok)
        if base == "command":
            idx += 1
            while idx < n and seg[idx] in {"-p", "-v", "-V", "--"}:
                end = seg[idx] == "--"
                idx += 1
                if end:
                    break
            continue
        if base == "builtin":
            idx += 1
            continue
        if base == "env":
            idx += 1
            while idx < n:
                t = seg[idx]
                if t in {"-S", "--split-string"} or t.startswith(
                    ("--split-string=", "-S")
                ):
                    return None, "Confirm env -S / --split-string command"
                if VAR_ASSIGN_RE.match(t) or t in {
                    "-",
                    "-i",
                    "-0",
                    "-v",
                    "--ignore-environment",
                    "--null",
                    "--debug",
                }:
                    idx += 1
                elif t in {"-u", "--unset", "-C", "--chdir"}:
                    idx += 2
                elif t.startswith(("--unset=", "--chdir=")) or (
                    t.startswith(("-u", "-C")) and len(t) > 2
                ):
                    idx += 1
                elif t == "--":
                    idx += 1
                    break
                elif t.startswith("-"):
                    return None, f"Confirm env with unrecognized flag: {t}"
                else:
                    break
            continue
        if base == "exec":
            idx += 1
            while idx < n:
                t = seg[idx]
                if t in {"-c", "-l"}:
                    idx += 1
                elif t == "-a":
                    idx += 2
                elif t == "--":
                    idx += 1
                    break
                else:
                    break
            continue
        if base == "time":
            idx += 1
            while idx < n:
                t = seg[idx]
                if t in {
                    "-p",
                    "-v",
                    "-a",
                    "-q",
                    "--portability",
                    "--verbose",
                    "--append",
                    "--quiet",
                } or t.startswith(("--format=", "--output=")):
                    idx += 1
                elif t in {"-f", "--format", "-o", "--output"}:
                    idx += 2
                elif t == "--":
                    idx += 1
                    break
                else:
                    break
            continue
        if base == "nice":
            idx += 1
            while idx < n:
                t = seg[idx]
                if t in {"-n", "--adjustment"}:
                    idx += 2
                elif (
                    t.startswith("--adjustment=")
                    or (t.startswith("-n") and len(t) > 2)
                    or (len(t) > 1 and t[0] == "-" and t[1:].isdigit())
                ):
                    idx += 1
                elif t == "--":
                    idx += 1
                    break
                else:
                    break
            continue
        if base == "nohup":
            idx += 1
            if idx < n and seg[idx] == "--":
                idx += 1
            continue
        if base == "timeout":
            idx += 1
            while idx < n:
                t = seg[idx]
                if (
                    t in {"--preserve-status", "--foreground", "-v", "--verbose"}
                    or t.startswith(("--kill-after=", "--signal="))
                    or (t.startswith(("-k", "-s")) and len(t) > 2)
                ):
                    idx += 1
                elif t in {"-k", "--kill-after", "-s", "--signal"}:
                    idx += 2
                elif t == "--":
                    idx += 1
                    break
                else:
                    break
            if idx < n and not seg[idx].startswith("-"):
                idx += 1
            continue
        if base == "setsid":
            idx += 1
            while idx < n:
                t = seg[idx]
                if t in {"-c", "--ctty", "-f", "--fork", "-w", "--wait"}:
                    idx += 1
                elif t == "--":
                    idx += 1
                    break
                else:
                    break
            continue
        if base == "stdbuf":
            idx += 1
            while idx < n:
                t = seg[idx]
                if t in {"-i", "--input", "-o", "--output", "-e", "--error"}:
                    idx += 2
                elif t.startswith(("--input=", "--output=", "--error=")) or (
                    t.startswith(("-i", "-o", "-e")) and len(t) > 2
                ):
                    idx += 1
                elif t == "--":
                    idx += 1
                    break
                else:
                    break
            continue
        break
    return idx, None


def positional_args(prog, rest):
    vflags = VALUE_FLAGS.get(prog, set())
    two_vflags = TWO_VALUE_FLAGS.get(prog, set())
    pos = []
    i = 0
    after_dd = False
    while i < len(rest):
        tok = rest[i]
        if not after_dd:
            if tok == "--":
                after_dd = True
                i += 1
                continue
            if tok in two_vflags:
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


def check_command(cmdline):
    try:
        lexer = shlex.shlex(cmdline, posix=True, punctuation_chars=";&|\n")
        lexer.whitespace = " \t\r"
        lexer.commenters = ""
        lexer.whitespace_split = True
        tokens = list(lexer)
    except ValueError:
        return "force_ask", "Could not safely parse shell command"

    segments = []
    cur = []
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
            if (
                tok in {"(", ")", "{", "}"}
                or tok.startswith(("(", "{", "<(", ">(", "<<<"))
                or tok.endswith((")", "}"))
                or "<(" in tok
                or ">(" in tok
                or "<<<" in tok
            ):
                ask_reason = (
                    ask_reason or f"Confirm shell grouping/redirection syntax: {tok}"
                )
            candidates = []
            for part in re.split(r"[<>]+", tok):
                if not part:
                    continue
                candidates.append(part)
                if "=" in part:
                    candidates.append(part.split("=", 1)[1])
            for candidate in candidates:
                matched = is_sensitive_path(candidate)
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
        prog = os.path.basename(seg[idx])
        rest = seg[idx + 1 :]
        pos = positional_args(prog, rest)

        if prog in {"rm", "unlink", "shred", "sudo", "nix-env", "nix-collect-garbage"}:
            return "deny", f"Blocked dangerous/imperative command: {prog}"
        if prog in {"ionice", "chrt", "strace", "ltrace"}:
            ask_reason = ask_reason or f"Confirm wrapper execution: {prog}"
            continue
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

        if prog in {"sh", "bash", "zsh", "dash", "fish"}:
            ask_reason = ask_reason or f"Confirm nested shell execution: {prog}"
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
        elif prog in {"eval", "xargs"}:
            ask_reason = ask_reason or f"Confirm indirect shell execution: {prog}"
        elif prog in {"nh", "nixos-rebuild", "rclone"}:
            ask_reason = ask_reason or f"Confirm system/sync command: {prog}"
        elif prog == "git":
            git_vflags = VALUE_FLAGS["git"]
            sub_idx = None
            has_config_override = False
            gi = 0
            after_dd = False
            while gi < len(rest):
                gtok = rest[gi]
                if not after_dd:
                    if gtok == "--":
                        after_dd = True
                        gi += 1
                        continue
                    if (
                        gtok in {"-c", "--config-env"}
                        or gtok.startswith("--config-env=")
                        or (gtok.startswith("-c") and len(gtok) > 2)
                    ):
                        has_config_override = True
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
            if has_config_override:
                ask_reason = (
                    ask_reason or "Confirm git config override (-c/--config-env)"
                )
            if pos[:1] and pos[0] in GIT_WRITE_SUBCMDS:
                ask_reason = ask_reason or f"Confirm git {pos[0]}"
            elif pos[:1] == ["branch"]:
                if len(pos) != 1:
                    ask_reason = ask_reason or "Confirm mutating git branch"
                elif sub_idx is not None:
                    for btok in rest[sub_idx + 1 :]:
                        if btok == "--":
                            break
                        if btok.startswith("-") and btok != "-":
                            flag_name = btok.split("=", 1)[0]
                            if flag_name not in GIT_BRANCH_RO_FLAGS:
                                ask_reason = (
                                    ask_reason
                                    or f"Confirm mutating git branch flag: {btok}"
                                )
                                break
        elif prog == "gh":
            if pos[:2] == ["repo", "delete"]:
                ask_reason = ask_reason or "Confirm gh repo delete"
            elif pos[:2] == ["pr", "merge"]:
                ask_reason = ask_reason or "Confirm gh pr merge"
            elif pos[:1] == ["release"]:
                ask_reason = ask_reason or "Confirm gh release"
            elif pos[:1] == ["api"]:
                ask_reason = ask_reason or "Confirm gh api"
        elif prog == "uv":
            if pos[:1] in (["sync"], ["add"], ["run"]):
                ask_reason = ask_reason or f"Confirm uv {pos[0]}"
        elif prog == "nix":
            for i, tok in enumerate(rest):
                if tok == "--option" and i + 1 < len(rest):
                    opt_key = rest[i + 1]
                    if opt_key in SENSITIVE_NIX_OPTIONS:
                        ask_reason = (
                            ask_reason or f"Confirm sensitive nix --option: {opt_key}"
                        )
                elif tok.startswith("--option="):
                    opt_key = tok.split("=", 1)[1]
                    if opt_key in SENSITIVE_NIX_OPTIONS:
                        ask_reason = (
                            ask_reason or f"Confirm sensitive nix --option: {opt_key}"
                        )
            if pos[:2] == ["flake", "check"]:
                if "--no-build" in rest and REQUIRED_NIX_FLAGS <= set(rest):
                    pass
                else:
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
                missing = sorted(REQUIRED_NIX_FLAGS - set(rest))
                if missing:
                    subcmd = " ".join(pos[:2]) if pos[:1] == ["flake"] else pos[0]
                    ask_reason = (
                        ask_reason
                        or f"Confirm nix {subcmd} missing required flags: {' '.join(missing)}"
                    )

    if ask_reason:
        return "force_ask", ask_reason
    return "allow", None


def main():
    try:
        raw = sys.stdin.read()
        data = json.loads(raw) if raw.strip() else {}
    except (json.JSONDecodeError, ValueError):
        emit("force_ask", "Hook failed to parse JSON payload")
        return

    tool = data.get("toolCall") or {}
    name = tool.get("name") or ""
    args = tool.get("args") or {}

    if name in {"read_file", "write_file", "edit_file"}:
        path = str(args.get("Path") or args.get("path") or "")
        expanded = os.path.expanduser(
            path.replace("${HOME}", HOME_DIR).replace("$HOME", HOME_DIR)
        )
        if path and not os.path.isabs(expanded):
            cwd = str(data.get("cwd") or (data.get("workspacePaths") or [""])[0] or "")
            if cwd:
                path = os.path.join(cwd, expanded)
        matched = is_sensitive_path(path)
        if matched:
            emit("deny", f"Blocked {name} on sensitive file: {matched}")
            return
        emit("allow")
        return

    if name == "run_command":
        cmdline = str(args.get("CommandLine") or args.get("commandLine") or "")
        decision, reason = check_command(cmdline)
        emit(decision, reason)
        return

    emit("allow")


if __name__ == "__main__":
    main()
