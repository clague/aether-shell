#!/usr/bin/env bash
# Connect to a Wi-Fi network through NetworkManager.
#
# Usage: wifi-connect.sh SSID [BSSID]
#   password, if any, in $WIFI_PASSWORD; set WIFI_HIDDEN=1 for a hidden SSID.
#
# Unlike a bare `nmcli device wifi connect`, this reuses the saved profile(s)
# for the SSID and updates their password when one is supplied, so retries do
# not pile up duplicate profiles ("iPhone", "iPhone 1", ...) with stale keys.
#
# Exit codes: 0 connected, 10 password needed, 11 password rejected,
#             12 network not visible, 13 timed out, 1 anything else.
set -uo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
PSK_HELPER="$SCRIPT_DIR/../cli/aether_cli/utils/nm_psk.py"
PASSWD_FILE=""
cleanup() {
    if [[ -n "$PASSWD_FILE" ]]; then
        rm -f -- "$PASSWD_FILE"
    fi
}
trap cleanup EXIT

ssid=${1:?usage: wifi-connect.sh SSID [BSSID]}
bssid=${2:-}
password=${WIFI_PASSWORD:-}
hidden=${WIFI_HIDDEN:-0}
unset WIFI_PASSWORD WIFI_HIDDEN

export LC_ALL=C

# nmcli -t/-g escapes ':' and '\' in values
unescape() { sed -e 's/\\:/:/g' -e 's/\\\\/\\/g'; }

fail() {
    echo "$2" >&2
    exit "$1"
}

have_password=0
if [[ -n "$password" ]]; then
    have_password=1
    PASSWD_FILE="$(mktemp)"
    chmod 600 "$PASSWD_FILE"
    printf '802-11-wireless-security.psk:%s\n' "$password" > "$PASSWD_FILE"
fi
unset password

if [[ "$hidden" != "1" ]]; then
    visible=$(nmcli -g SSID device wifi list | unescape | grep -Fxc -- "$ssid" || true)
    if [[ "$visible" -eq 0 ]]; then
        fail 12 "No network with SSID '$ssid' found"
    fi
fi

# Saved profiles for this SSID, most recently used first
profiles=()
while IFS=: read -r uuid ts; do
    profiles+=("$uuid")
done < <(
    while IFS=: read -r uuid type; do
        [[ "$type" == "802-11-wireless" ]] || continue
        p_ssid=$(nmcli -g 802-11-wireless.ssid connection show uuid "$uuid" 2>/dev/null | unescape)
        [[ "$p_ssid" == "$ssid" ]] || continue
        ts=$(nmcli -g connection.timestamp connection show uuid "$uuid" 2>/dev/null)
        echo "${ts:-0}:$uuid"
    done < <(nmcli -g UUID,TYPE connection show) | sort -rn | awk -F: '{print $2":"$1}'
)

if [[ "$have_password" -eq 1 ]]; then
    for uuid in "${profiles[@]}"; do
        if ! python3 "$PSK_HELPER" "$uuid" "$PASSWD_FILE" >/dev/null 2>&1; then
            fail 1 "Could not update the saved password"
        fi
    done
fi

if [[ ${#profiles[@]} -gt 0 ]]; then
    cmd=(nmcli --wait 45 connection up uuid "${profiles[0]}")
    if [[ "$have_password" -eq 1 ]]; then
        cmd+=(passwd-file "$PASSWD_FILE")
    fi
elif [[ "$have_password" -eq 1 || "$hidden" == "1" ]]; then
    create=(nmcli connection add type wifi con-name "$ssid" ifname "*" ssid "$ssid")
    if [[ "$hidden" == "1" ]]; then
        create+=(802-11-wireless.hidden yes)
    fi
    if [[ "$have_password" -eq 1 ]]; then
        create+=(802-11-wireless-security.key-mgmt wpa-psk)
    fi
    if [[ -n "$bssid" ]]; then
        create+=(802-11-wireless.bssid "$bssid")
    fi
    if ! add_out=$("${create[@]}" 2>&1); then
        fail 1 "Could not create connection profile: $add_out"
    fi
    uuid=$(nmcli -g connection.uuid connection show id "$ssid" 2>/dev/null | head -n 1)
    if [[ -z "$uuid" ]]; then
        fail 1 "Could not find the new connection profile"
    fi
    if [[ "$have_password" -eq 1 ]]; then
        if ! python3 "$PSK_HELPER" "$uuid" "$PASSWD_FILE" >/dev/null 2>&1; then
            nmcli connection delete uuid "$uuid" >/dev/null 2>&1 || true
            fail 1 "Could not save the password"
        fi
        cmd=(nmcli --wait 45 connection up uuid "$uuid" passwd-file "$PASSWD_FILE")
    else
        cmd=(nmcli --wait 45 connection up uuid "$uuid")
    fi
else
    cmd=(nmcli --wait 45 device wifi connect "$ssid")
    [[ -n "$bssid" ]] && cmd+=(bssid "$bssid")
fi

if out=$("${cmd[@]}" 2>&1); then
    echo "$out"
    exit 0
fi

echo "$out" >&2
case "$out" in
*"Secrets were required"* | *"No secrets"* | *"secrets were required"*)
    [[ "$have_password" -eq 1 ]] && exit 11
    exit 10
    ;;
*"No network with SSID"*) exit 12 ;;
*"Timeout"* | *"timed out"*) exit 13 ;;
*) exit 1 ;;
esac
