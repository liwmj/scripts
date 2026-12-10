#!/usr/bin/env bash

set -Eeuo pipefail

###############################################################################
# Restore Linux laptop power / WiFi capture configuration to a remote host.
#
# Usage:
#   ./restore.sh [ssh-host]
#
# Default ssh-host: kali
#
# The script uploads the four config files in this directory to a temporary
# directory on the remote host, then installs them with sudo install so that
# ownership and permissions are correct.
###############################################################################

usage() {
    cat <<'EOF'
Usage:
  ./restore.sh [ssh-host]

Default ssh-host: kali

Examples:
  ./restore.sh kali
  ./restore.sh user@your-kali-host
  ssh -o ProxyJump=bastion ...  # configure via ~/.ssh/config first
EOF
}

case "${1:-}" in
    -h|--help)
        usage
        exit 0
        ;;
esac

HOST="${1:-kali}"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

command -v ssh >/dev/null 2>&1 || { echo "[ERROR] ssh not found" >&2; exit 1; }
command -v scp >/dev/null 2>&1 || { echo "[ERROR] scp not found" >&2; exit 1; }

echo "[INFO] Target host: ${HOST}"
echo "[INFO] Checking SSH connectivity..."
ssh "$HOST" true

REMOTE_TMP="$(ssh "$HOST" 'mktemp -d /tmp/linux-laptop-config.XXXXXX')"
cleanup() {
    ssh "$HOST" "rm -rf -- '${REMOTE_TMP}'" >/dev/null 2>&1 || true
}
trap cleanup EXIT

upload_and_install() {
    local src_name="$1"
    local dest_path="$2"
    local mode="$3"

    echo "[INFO] Uploading ${src_name} -> ${HOST}:${dest_path} (mode ${mode})"
    scp -q "${SCRIPT_DIR}/${src_name}" "${HOST}:${REMOTE_TMP}/${src_name}"
    ssh "$HOST" "sudo install -D -o root -g root -m ${mode} '${REMOTE_TMP}/${src_name}' '${dest_path}'"
}

upload_and_install \
    "wifi-monitor.conf" \
    "/etc/NetworkManager/dispatcher.d/wifi-monitor.conf" \
    "644"

upload_and_install \
    "99-lid-ignore.conf" \
    "/etc/systemd/logind.conf.d/99-lid-ignore.conf" \
    "644"

upload_and_install \
    "99-power-wakeup.rules" \
    "/etc/udev/rules.d/99-power-wakeup.rules" \
    "644"

upload_and_install \
    "99-disable-wifi-powersave" \
    "/etc/NetworkManager/dispatcher.d/99-disable-wifi-powersave" \
    "755"

upload_and_install \
    "98-wifi-monitor" \
    "/etc/NetworkManager/dispatcher.d/98-wifi-monitor" \
    "755"

echo
echo "[INFO] Installed files:"
ssh "$HOST" '
    for f in \
        /etc/systemd/logind.conf.d/99-lid-ignore.conf \
        /etc/udev/rules.d/99-power-wakeup.rules \
        /etc/NetworkManager/dispatcher.d/99-disable-wifi-powersave \
        /etc/NetworkManager/dispatcher.d/98-wifi-monitor \
        /etc/NetworkManager/dispatcher.d/wifi-monitor.conf
    do
        if [ -e "$f" ]; then
            stat -c "%a %U:%G %n" "$f" 2>/dev/null || ls -l "$f"
        else
            echo "MISSING $f"
        fi
    done
'

echo
echo "[INFO] Runtime checks (best effort):"
echo -n "  HandleLidSwitch: "
ssh "$HOST" 'busctl get-property org.freedesktop.login1 /org/freedesktop/login1 org.freedesktop.login1.Manager HandleLidSwitch 2>/dev/null || echo "unknown"'

echo -n "  AC wakeup: "
ssh "$HOST" 'cat /sys/class/power_supply/AC/power/wakeup 2>/dev/null || echo "unknown"'

echo
echo "[DONE] Configuration restored."
echo "[NOTE] logind / udev changes may require reboot or service reload to take effect."
echo "[NOTE] NetworkManager dispatcher scripts apply on next interface up event."
