#!/usr/bin/env bash
#
# autoindex-links.sh — extract direct file links from an nginx/lighttpd autoindex page.
#
# Origin (rewritten): xdtianyu/scripts net/url.sh, net/lurl.sh,
#   net/ngnix_autoindex_2_download_link.sh
# What changed: removed hard-coded "curl -k"; added TLS verification by default,
#   proper HTML parsing, correct relative-URL resolution, Basic auth via env,
#   optional same-origin recursive crawl with depth limit and dedup.
# Dependencies (all open source): curl, python3
#
set -Eeuo pipefail

PROG="${0##*/}"

usage() {
    cat <<EOF
Usage:
  $PROG URL [options]

Print one direct download URL per line from an autoindex directory page.

Options:
  -u, --user USER       HTTP Basic auth user
  -p, --password PASS   HTTP Basic auth password
  -k, --insecure        Disable TLS certificate verification (default: verify)
  -r, --recursive       Follow subdirectory links within the same origin
      --max-depth N     Recursion depth for -r (default: 3)
  -h, --help            Show this help

Environment:
  AP_LINKS_USER, AP_LINKS_PASSWORD   Default Basic auth credentials

Examples:
  $PROG https://example.com/downloads/
  $PROG -u alice -p secret https://example.com/private/
  $PROG --recursive --max-depth 2 https://example.com/mirror/
EOF
}

die() { printf '[ERROR] %s\n' "$*" >&2; exit 1; }

URL=""
USER_NAME="${AP_LINKS_USER:-}"
PASSWORD="${AP_LINKS_PASSWORD:-}"
INSECURE=false
RECURSIVE=false
MAX_DEPTH=3

while (($#)); do
    case "$1" in
        -u|--user)       [[ $# -ge 2 ]] || die "$1 needs a value"; USER_NAME="$2"; shift 2 ;;
        -p|--password)   [[ $# -ge 2 ]] || die "$1 needs a value"; PASSWORD="$2"; shift 2 ;;
        -k|--insecure)   INSECURE=true; shift ;;
        -r|--recursive)  RECURSIVE=true; shift ;;
        --max-depth)     [[ $# -ge 2 ]] || die "$1 needs a value"; MAX_DEPTH="$2"; shift 2 ;;
        -h|--help)       usage; exit 0 ;;
        -*)              die "unknown option: $1" ;;
        *)               [[ -z "$URL" ]] || die "only one URL allowed"; URL="$1"; shift ;;
    esac
done

[[ -n "$URL" ]] || { usage >&2; exit 2; }
[[ "$URL" == http://* || "$URL" == https://* ]] || die "URL must start with http:// or https://"
command -v curl >/dev/null 2>&1 || die "curl not found"
command -v python3 >/dev/null 2>&1 || die "python3 not found"

ORIGIN="$(python3 -c 'import sys; from urllib.parse import urlparse; u=urlparse(sys.argv[1]); print(u.scheme+"://"+u.netloc)' "$URL")"

# Use plain newline-delimited strings for dedup so this works on bash 3.2 (macOS).
VISITED_PAGES=""
PRINTED_FILES=""

fetch_hrefs() {
    local page="$1"
    local -a args=(-fsSL --compressed --max-time 30)
    [[ -n "$USER_NAME" ]] && args+=(--user "${USER_NAME}:${PASSWORD}")
    [[ "$INSECURE" == true ]] && args+=(--insecure)

    curl "${args[@]}" "$page" | python3 -c '
import sys
from html.parser import HTMLParser
from urllib.parse import urljoin
base = sys.argv[1]
class Parser(HTMLParser):
    def handle_starttag(self, tag, attrs):
        if tag.lower() != "a":
            return
        for key, val in attrs:
            if key.lower() == "href" and val:
                print(urljoin(base, val))
                return
Parser().feed(sys.stdin.read())
' "$page"
}

walk() {
    local page="$1" depth="$2"

    [[ "$depth" -le "$MAX_DEPTH" ]] || return 0
    case $'\n'"$VISITED_PAGES"$'\n' in *$'\n'"$page"$'\n'*) return 0 ;; esac
    VISITED_PAGES="${VISITED_PAGES}${page}"$'\n'

    local href
    while IFS= read -r href; do
        [[ -n "$href" ]] || continue
        if [[ "$RECURSIVE" == true && "$href" == */ && "$href" == "$ORIGIN"/* ]]; then
            walk "$href" "$((depth + 1))"
        else
            case $'\n'"$PRINTED_FILES"$'\n' in *$'\n'"$href"$'\n'*) continue ;; esac
            PRINTED_FILES="${PRINTED_FILES}${href}"$'\n'
            printf '%s\n' "$href"
        fi
    done < <(fetch_hrefs "$page")
}

walk "$URL" 0
