#!/usr/bin/env bash
#
# freeswitch-users.sh — generate FreeSWITCH bulk user XML from a number range.
#
# Origin (rewritten): xdtianyu/scripts newuser.sh
# What changed: hard-coded extension 1000 template kept but made fully
#   parameterisable; output directory as argument; no side effects in CWD.
# Dependencies (all open source): FreeSWITCH (template target), bash
#
set -Eeuo pipefail

PROG="${0##*/}"

usage() {
    cat <<EOF
Usage:
  $PROG START END [-o OUTPUT_DIR] [--domain DOMAIN]

Generate one FreeSWITCH user XML file per extension number in [START, END].

Options:
  -o, --output DIR    Output directory (default: ./xml)
      --domain NAME   sip domain (default: \$\${domain})
  -h, --help          Show this help

Example:
  $PROG 10000 10099 -o /etc/freeswitch/directory/default
EOF
}

die() { printf '[ERROR] %s\n' "$*" >&2; exit 1; }

[[ $# -ge 2 ]] || { usage >&2; exit 2; }
START="$1"; END="$2"; shift 2
[[ "$START" =~ ^[0-9]+$ && "$END" =~ ^[0-9]+$ ]] || die "START and END must be integers"
[[ "$START" -le "$END" ]] || die "START must be <= END"

OUTPUT_DIR="./xml"
DOMAIN='$${domain}'

while (($#)); do
    case "$1" in
        -o|--output) [[ $# -ge 2 ]] || die "$1 needs a value"; OUTPUT_DIR="$2"; shift 2 ;;
        --domain)    [[ $# -ge 2 ]] || die "$1 needs a value"; DOMAIN="$2"; shift 2 ;;
        -h|--help)   usage; exit 0 ;;
        -*)          die "unknown option: $1" ;;
        *)           die "unexpected argument: $1" ;;
    esac
done

mkdir -p "$OUTPUT_DIR"

for (( i = START; i <= END; i++ )); do
    cat > "${OUTPUT_DIR}/${i}.xml" <<EOF
<include>
  <user id="$i">
    <params>
      <param name="password" value="\$\${default_password}"/>
      <param name="vm-password" value="$i"/>
    </params>
    <variables>
      <variable name="toll_allow" value="domestic,international,local"/>
      <variable name="accountcode" value="$i"/>
      <variable name="user_context" value="default"/>
      <variable name="effective_caller_id_name" value="Extension $i"/>
      <variable name="effective_caller_id_number" value="$i"/>
      <variable name="outbound_caller_id_name" value="\$\${outbound_caller_name}"/>
      <variable name="outbound_caller_id_number" value="\$\${outbound_caller_id}"/>
      <variable name="callgroup" value="techsupport"/>
    </variables>
  </user>
</include>
EOF
done

printf 'Generated %d user XML files in %s\n' "$((END - START + 1))" "$OUTPUT_DIR"
