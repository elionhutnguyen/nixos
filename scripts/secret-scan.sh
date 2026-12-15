# shellcheck shell=bash
# Shared secret-detection helper for `ai` and `gcm`.
# Reads stdin; exits 0 if a possible secret/token/private key is found, 1 otherwise.
grep -Eq '((^|[^A-Za-z0-9_-])(sk-[A-Za-z0-9_-]{16,}|nvapi-[A-Za-z0-9_-]{16,}|AIza[0-9A-Za-z_-]{35}|gh[pousr]_[A-Za-z0-9]{20,}|github_pat_[A-Za-z0-9_]{22,}|(AKIA|ASIA)[0-9A-Z]{16}|xox[baprs]-[A-Za-z0-9-]{10,}|hf_[A-Za-z0-9]{20,}|eyJ[A-Za-z0-9_-]{10,}\.eyJ)|-----BEGIN [A-Z ]*PRIVATE KEY-----)'
