# shellcheck shell=bash

if [[ "${1:-}" == "-h" || "${1:-}" == "--help" ]]; then
	cat <<'EOF'
Usage: noctalia-file-search

List files and directories under $HOME for Noctalia's Everything Launcher (/f),
respecting ~/.config/noctalia/file-ignore when present.
EOF
	exit 0
fi

ignore_file="${XDG_CONFIG_HOME:-$HOME/.config}/noctalia/file-ignore"
cd "$HOME" || exit
if [[ -r "$ignore_file" ]]; then
	fd --hidden --follow --max-results 5000 --ignore-file "$ignore_file" --format $'{/}\t~/{}' . 2>/dev/null || true
else
	fd --hidden --follow --max-results 5000 --format $'{/}\t~/{}' . 2>/dev/null || true
fi
