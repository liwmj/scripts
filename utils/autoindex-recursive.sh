#!/usr/bin/env bash
#
# autoindex-recursive.sh — recursive variant of autoindex-links.sh.
#
# Origin (rewritten): xdtianyu/scripts net/DownloadHelper/index2link.py + mirror.py
# What changed: Python 2 + author-specific config.json/cookies removed.
#   Now calls autoindex-links.sh with --recursive and optionally rewrites the
#   origin to a list of mirror prefixes supplied on the command line.
# Dependencies (all open source): curl, python3
#
set -Eeuo pipefail

PROG="${0##*/}"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

usage() {
    cat <<EOF
Usage:
  $PROG URL [--mirror PREFIX ...]

Recursively list all file URLs under an autoindex root.
With --mirror, each URL is printed once per mirror prefix (original first).

Example:
  $PROG https://example.com/mirror/ \\
    --mirror https://mirror-a.example.com/mirror/ \\
             https://mirror-b.example.com/mirror/
EOF
}

die() { printf '[ERROR] %s\n' "$*" >&2; exit 1; }

[[ $# -ge 1 ]] || { usage >&2; exit 2; }
URL="$1"; shift
[[ -x "$SCRIPT_DIR/autoindex-links.sh" ]] || die "autoindex-links.sh not found next to this script"

MIRRORS=()
while (($#)); do
    case "$1" in
        --mirror) shift; while [[ $# -gt 0 && "$1" != --* ]]; do MIRRORS+=("$1"); shift; done ;;
        -h|--help) usage; exit 0 ;;
        -*) die "unknown option: $1" ;;
        *) die "unexpected argument: $1" ;;
    esac
done

ORIGIN="$(python3 -c 'import sys; from urllib.parse import urlparse; u=urlparse(sys.argv[1]); print(u.scheme+"://"+u.netloc)' "$URL")"

# Read line by line (no mapfile: macOS ships bash 3.2).
"$SCRIPT_DIR/autoindex-links.sh" "$URL" --recursive | while IFS= read -r link; do
    [[ -n "$link" ]] || continue
    printf '%s\n' "$link"
    if [[ ${#MIRRORS[@]} -gt 0 && "$link" == "$ORIGIN"/* ]]; then
        suffix="${link#"$ORIGIN"}"
        for mirror in "${MIRRORS[@]}"; do
            printf '%s\n' "${mirror%/}${suffix}"
        done
    fi
done
