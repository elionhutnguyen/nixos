# shellcheck shell=bash

usage() {
	cat <<'EOF'
Usage: keys [-h|--help]

Open the interactive fzf cheatsheet across TOML catalogs and live configs.

Options:
  -h, --help  Show this help message
EOF
}

case "${1:-}" in
"") ;;
-h | --help)
	usage
	exit 0
	;;
*)
	printf 'keys: unknown option: %s\n' "$1" >&2
	usage >&2
	exit 1
	;;
esac

cache_dir="${XDG_CACHE_HOME:-$HOME/.cache}/keys"
cache_file="$cache_dir/entries.tsv"
repo="$HOME/workspace/nixos"

needs_refresh=0
if [[ ! -s "$cache_file" ]]; then
	needs_refresh=1
else
	for src in \
		"$repo/config/cheatsheet" \
		"$repo"/config/cheatsheet/*.toml \
		"$repo/config/umbriel/config.toml" \
		"$repo/config/nvim/init.lua" \
		"$repo/aspects/cli-tools.nix" \
		"$repo/aspects/zsh.nix" \
		"$repo/scripts/keys.py" \
		"$KEYS_PY_SCRIPT"; do
		if [[ -e "$src" && "$src" -nt "$cache_file" ]]; then
			needs_refresh=1
			break
		fi
	done
fi

if ((needs_refresh)); then
	mkdir -p "$cache_dir"
	tmp=$(mktemp "$cache_dir/entries.tsv.XXXXXX")
	if python3 "$KEYS_PY_SCRIPT" >"$tmp"; then
		mv -f "$tmp" "$cache_file"
	else
		rm -f -- "$tmp"
		exit 1
	fi
fi

out=$(
	fzf \
		--ansi \
		--delimiter=$'\t' \
		--with-nth=1 \
		--layout=reverse \
		--border=rounded \
		--height=100% \
		--prompt="Cheatsheet > " \
		--header="Search commands & keybinds (e.g. [Nix] [Git] [Files] [Custom] [Umbriel] [Neovim] [Yazi] [Zsh])  |  Enter: copy cmd  |  Ctrl+Y: copy example  |  Esc: close" \
		--preview-window='down,30%,wrap,border-top' \
		--preview='printf "\033[1;36m[%s]\033[0m  \033[1m%s\033[0m\n\n\033[1;33mWhat:\033[0m    %s\n\033[1;32mExample:\033[0m %s\n\033[1;35mTip:\033[0m     %s\n" {5} {2} {6} {3} {4}' \
		--expect=ctrl-y <"$cache_file"
) || true
if [[ -n "$out" ]]; then
	{
		IFS= read -r key || true
		IFS= read -r selected || true
	} <<<"$out"
	if [[ -n "$selected" ]]; then
		if [[ "$key" == "ctrl-y" ]]; then
			val=$(printf '%s\n' "$selected" | cut -f3)
		else
			val=$(printf '%s\n' "$selected" | cut -f2)
		fi
		if [[ -n "$val" ]]; then
			printf '%s' "$val" | wl-copy >/dev/null 2>&1
		fi
	fi
fi
