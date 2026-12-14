import argparse
import pathlib
import sys


def resolve_target(target, global_path):
    if target == "global":
        if not global_path.is_file():
            print(
                f"ai instructions: global file not found: {global_path}",
                file=sys.stderr,
            )
            sys.exit(1)
        return global_path
    p = pathlib.Path(target).expanduser()
    if p.is_file():
        return p.resolve()
    if p.is_dir():
        candidate = p / "GEMINI.md"
        if candidate.is_file():
            return candidate.resolve()
    if (
        len(p.parts) == 1
        and target not in (".", "..")
        and not p.is_absolute()
        and not target.startswith("~")
    ):
        ws_candidate = pathlib.Path.home() / "workspace" / target / "GEMINI.md"
        if ws_candidate.is_file():
            return ws_candidate.resolve()
    print(
        f"ai instructions: target not found: {target} (expected 'global', file, dir with GEMINI.md, or ~/workspace/{target}/GEMINI.md)",
        file=sys.stderr,
    )
    sys.exit(1)


def main():
    parser = argparse.ArgumentParser(prog="ai instructions")
    parser.add_argument(
        "--global", dest="global_file", required=True, help="Path to Global GEMINI.md"
    )
    parser.add_argument(
        "targets",
        nargs="*",
        help="Targets to combine in order ('global', project name, dir, or file; defaults to 'global')",
    )
    args = parser.parse_args()

    global_path = pathlib.Path(args.global_file).expanduser().resolve()
    targets = args.targets or ["global"]

    resolved = []
    seen = set()
    for target in targets:
        p = resolve_target(target, global_path)
        if p not in seen:
            seen.add(p)
            resolved.append(p)

    sections = []
    labels = []
    for p in resolved:
        content = p.read_text(encoding="utf-8").strip()
        if not content:
            continue
        sections.append(content)
        if p == global_path:
            label = "global"
        elif p.name == "GEMINI.md" and p.parent.name:
            label = f"{p.parent.name}/{p.name}"
        else:
            label = p.name
        labels.append(label)

    compiled = "\n\n---\n\n".join(sections) + ("\n" if sections else "")
    sys.stdout.write(compiled)

    size_bytes = len(compiled.encode("utf-8"))
    size_kb = size_bytes / 1024
    tokens = max(1, round(size_bytes / 4))
    summary = " + ".join(labels)
    print(
        f"ai instructions: {summary} — {size_kb:.1f} KB (~{tokens} tokens)",
        file=sys.stderr,
    )


if __name__ == "__main__":
    main()
