#!/usr/bin/env bash
#
# aria2-adduri.sh — add download URIs to aria2 via JSON-RPC.
#
# Origin (rewritten): xdtianyu/scripts net/transmission/aria2-rpc.sh
# What changed: removed hard-coded example.com mirror list, HTTP_USER/TOKEN and
#   Python-2 URL quoting. All settings now come from env vars; proper JSON
#   escaping via python3; token optional (aria2 without --rpc-secret).
# Dependencies (all open source): curl, python3, aria2 daemon
#
set -Eeuo pipefail

PROG="${0##*/}"

usage() {
    cat <<EOF
Usage:
  $PROG URL [URL...]

Add one or more download URIs to a running aria2 daemon.

Environment:
  ARIA2_RPC_URL        JSON-RPC endpoint (default: http://127.0.0.1:6800/jsonrpc)
  ARIA2_RPC_SECRET     aria2 --rpc-secret token (optional)
  ARIA2_RPC_USER       HTTP Basic auth user (optional)
  ARIA2_RPC_PASSWORD   HTTP Basic auth password (optional)
  ARIA2_SPLIT          split count (default: 10)
  ARIA2_MAX_CONNECTIONS   max connections per server (default: 10)
  ARIA2_SEED_RATIO     seed ratio (default: 1.0)

Example:
  export ARIA2_RPC_SECRET='my-secret'
  $PROG 'https://example.com/file.tar.gz'
EOF
}

die() { printf '[ERROR] %s\n' "$*" >&2; exit 1; }

[[ $# -ge 1 ]] || { usage >&2; exit 2; }
[[ "$1" == "--help" ]] && { usage; exit 0; }

RPC_URL="${ARIA2_RPC_URL:-http://127.0.0.1:6800/jsonrpc}"
SECRET="${ARIA2_RPC_SECRET:-}"
RPC_USER="${ARIA2_RPC_USER:-}"
RPC_PASS="${ARIA2_RPC_PASSWORD:-}"
SPLIT="${ARIA2_SPLIT:-10}"
MAX_CONN="${ARIA2_MAX_CONNECTIONS:-10}"
SEED_RATIO="${ARIA2_SEED_RATIO:-1.0}"

command -v curl >/dev/null 2>&1 || die "curl not found"
command -v python3 >/dev/null 2>&1 || die "python3 not found"

PAYLOAD="$(python3 - "$SECRET" "$SPLIT" "$MAX_CONN" "$SEED_RATIO" "$@" <<'PY'
import json, sys
secret, split, conn, ratio, *uris = sys.argv[1:]
params = []
if secret:
    params.append("token:" + secret)
params.append(uris)
params.append({
    "split": split,
    "max-connection-per-server": conn,
    "seed-ratio": ratio,
})
print(json.dumps({"jsonrpc": "2.0", "method": "aria2.addUri", "id": 1, "params": params}))
PY
)"

args=(-fsSL --max-time 30 -H 'Content-Type: application/json' --data-binary "$PAYLOAD")
[[ -n "$RPC_USER" ]] && args+=(--user "${RPC_USER}:${RPC_PASS}")

curl "${args[@]}" "$RPC_URL"
printf '\n'
