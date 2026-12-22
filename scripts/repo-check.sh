# shellcheck shell=bash

export PYTHONDONTWRITEBYTECODE=1

usage() {
	cat <<'EOF'
Usage: repo-check [-f|--fix] [-a|--full] [repo-dir] [-h|--help]

Zero-pollution formatter, linter, and offline flake evaluator for the NixOS repo.

Options:
  -f, --fix   Auto-format Nix, shell, Python, and Lua/Luau files before checking
  -a, --full  Also run offline read-only nix eval across all nixosConfigurations
  -h, --help  Show this help message
EOF
}

fix_mode=0
full_mode=0
repo_arg=""

while (($# > 0)); do
	case "$1" in
	-h | --help)
		usage
		exit 0
		;;
	-f | --fix)
		fix_mode=1
		shift
		;;
	-a | --full)
		full_mode=1
		shift
		;;
	-*)
		printf 'repo-check: unknown option: %s\n' "$1" >&2
		usage >&2
		exit 1
		;;
	*)
		if [[ -n "$repo_arg" ]]; then
			printf 'repo-check: unexpected extra argument: %s\n' "$1" >&2
			usage >&2
			exit 1
		fi
		repo_arg="$1"
		shift
		;;
	esac
done

if [[ -n "$repo_arg" ]]; then
	cd "$repo_arg" || exit
fi

if ! repo_root=$(git rev-parse --show-toplevel 2>/dev/null); then
	printf 'repo-check: not inside a git repository.\n' >&2
	exit 1
fi
cd "$repo_root" || exit

failed=0
run_step() {
	local label="$1"
	shift
	printf '==> %s\n' "$label"
	if ! "$@"; then
		failed=1
	fi
}

if ((fix_mode)); then
	run_step "nixfmt" fd -e nix -X nixfmt
	run_step "shfmt -w" shfmt -w scripts/*.sh
	run_step "ruff format" ruff format --no-cache scripts/
	run_step "stylua" stylua config/nvim/init.lua config/wezterm/wezterm.lua config/noctalia/plugins/*.luau
fi

run_step "nixfmt --check" fd -e nix -X nixfmt --check
run_step "statix check ." statix check .
run_step "deadnix ." deadnix .
run_step "ruff check" ruff check --no-cache scripts/
run_step "ruff format --check" ruff format --check --no-cache scripts/
run_step "shellcheck" shellcheck scripts/*.sh
run_step "shfmt -d" shfmt -d scripts/*.sh
run_step "stylua --check" stylua --check config/nvim/init.lua config/wezterm/wezterm.lua config/noctalia/plugins/*.luau
run_step "toml validate" fd -e toml config -X python3 -B -c 'import pathlib, sys, tomllib; [tomllib.loads(pathlib.Path(p).read_text(encoding="utf-8")) for p in sys.argv[1:]]'
run_step "keys.py parse" python3 -B -c 'import sys; sys.path.insert(0, "scripts"); import keys; rows = keys.collect_rows(); assert len(rows) > 0, "no rows collected"'
if command -v umbriel >/dev/null 2>&1; then
	run_step "umbriel config validate" umbriel config validate
fi

if ((failed)); then
	printf 'repo-check: one or more checks failed.\n' >&2
	exit 1
fi

if ((full_mode)); then
	untracked_nix=$(git status --porcelain -- '*.nix' | grep '^?? ' || true)
	if [[ -n "$untracked_nix" ]]; then
		printf 'repo-check: warning: untracked .nix files (skipped by flakes until git add):\n%s\n' "$untracked_nix" >&2
	fi

	printf '==> nix eval (hosts)\n'
	if ! mapfile -t hosts < <(
		nix eval --offline --no-write-lock-file --no-update-lock-file --no-allow-import-from-derivation --read-only \
			--json .#nixosConfigurations --apply builtins.attrNames | jq -r '.[]'
	); then
		printf 'repo-check: failed to list nixosConfigurations.\n' >&2
		exit 1
	fi

	for host in "${hosts[@]}"; do
		run_step "nix eval ($host)" \
			nix eval --offline --no-write-lock-file --no-update-lock-file --no-allow-import-from-derivation --read-only \
			--raw ".#nixosConfigurations.$host.config.system.build.toplevel.name"
		printf '\n'
	done

	if ((failed)); then
		printf 'repo-check: one or more host evaluations failed.\n' >&2
		exit 1
	fi
fi

printf 'repo-check: all checks passed.\n'
