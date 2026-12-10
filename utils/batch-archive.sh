#!/usr/bin/env bash
#
# batch-archive.sh — archive each immediate subdirectory into its own file.
#
# Origin (rewritten): xdtianyu/scripts zip/d2t.sh + zip/d2z.sh
# What changed: fixed unquoted paths, added format/dir options, skip existing
#   archives instead of blindly overwriting, --dry-run support.
# Dependencies (all open source): tar or zip
#
set -Eeuo pipefail

PROG="${0##*/}"

usage() {
    cat <<EOF
Usage:
  $PROG [-f tar|zip] [-d DIR] [options]

For each immediate subdirectory of DIR, create <subdir>.tar or <subdir>.zip
in the same parent directory. Existing archives are skipped unless --force.

Options:
  -f, --format tar|zip   Archive format (default: tar)
  -d, --directory DIR    Directory to scan (default: .)
      --force            Overwrite existing archives
      --dry-run          Print what would be done, do not write
  -h, --help             Show this help
EOF
}

die() { printf '[ERROR] %s\n' "$*" >&2; exit 1; }

FORMAT="tar"
TARGET_DIR="."
FORCE=false
DRY_RUN=false

while (($#)); do
    case "$1" in
        -f|--format)  [[ $# -ge 2 ]] || die "$1 needs a value"; FORMAT="$2"; shift 2 ;;
        -d|--directory) [[ $# -ge 2 ]] || die "$1 needs a value"; TARGET_DIR="$2"; shift 2 ;;
        --force)      FORCE=true; shift ;;
        --dry-run)    DRY_RUN=true; shift ;;
        -h|--help)    usage; exit 0 ;;
        -*)           die "unknown option: $1" ;;
        *)            die "unexpected argument: $1" ;;
    esac
done

[[ "$FORMAT" == "tar" || "$FORMAT" == "zip" ]] || die "format must be tar or zip"
[[ -d "$TARGET_DIR" ]] || die "not a directory: $TARGET_DIR"
if [[ "$FORMAT" == "tar" ]]; then
    command -v tar >/dev/null 2>&1 || die "tar not found"
else
    command -v zip >/dev/null 2>&1 || die "zip not found"
fi

TARGET_DIR="$(cd "$TARGET_DIR" && pwd -P)"
count=0

while IFS= read -r -d '' subdir; do
    name="$(basename "$subdir")"
    archive="${TARGET_DIR}/${name}.${FORMAT}"

    if [[ -e "$archive" && "$FORCE" != true ]]; then
        printf '[SKIP] %s (exists)\n' "$archive"
        continue
    fi

    if [[ "$DRY_RUN" == true ]]; then
        printf '[DRY]  %s -> %s\n' "$subdir" "$archive"
    else
        printf '[ARCHIVE] %s -> %s\n' "$name" "$archive"
        if [[ "$FORMAT" == "tar" ]]; then
            tar -cf "$archive" -C "$TARGET_DIR" "$name"
        else
            ( cd "$TARGET_DIR" && zip -qr "$archive" "$name" )
        fi
    fi
    count=$((count + 1))
done < <(find "$TARGET_DIR" -mindepth 1 -maxdepth 1 -type d -print0 | sort -z)

printf 'Done: %d subdirectory(ies).\n' "$count"
