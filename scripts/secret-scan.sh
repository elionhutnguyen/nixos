# shellcheck shell=bash
# Shared secret-detection helper for `ai` and `gcm`.
# Reads stdin; exits 0 if a possible secret/token/private key is found (or on missing/empty patterns), 1 otherwise.
patterns_file="${SECRET_PATTERNS_FILE:-$(dirname -- "$0")/secret-patterns.txt}"
if [[ ! -r "$patterns_file" ]]; then
	printf 'secret-scan: unreadable patterns file: %s\n' "$patterns_file" >&2
	exit 0
fi
pattern=$(grep -Ev '^[[:space:]]*(#|$)' "$patterns_file" | paste -sd '|' - || true)
if [[ -z "$pattern" ]]; then
	printf 'secret-scan: no patterns loaded from: %s\n' "$patterns_file" >&2
	exit 0
fi
grep -Eq "$pattern"
