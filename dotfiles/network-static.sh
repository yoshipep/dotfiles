#!/bin/bash

# ============================================================================
# STATIC IP VIA NETWORKMANAGER
# ============================================================================
# Writes /etc/network.conf into one NetworkManager profile and brings it up.
# NetworkManager keeps the profile and restores it at boot, so this only runs
# when the config changes: from install_env.sh and `net config`.
#
#   ethernet: a profile named "static-wan" bound to WAN_IFACE
#   wifi:     the saved connection for WIFI_SSID, switched to the static address
#
# Debian's ifupdown keeps any interface listed in /etc/network/interfaces away
# from NetworkManager (and runs its own DHCP on it), so WAN_IFACE's stanza is
# commented out first. The original is kept as /etc/network/interfaces.pre-nm.
# ============================================================================

CONFIG_FILE="/etc/network.conf"
PROFILE="static-wan"
IFACES_FILE="/etc/network/interfaces"

die() { echo "[!] ERROR: $*" >&2; exit 1; }

check_root() {
    [[ $EUID -eq 0 ]] || die "$0 must be run as root"
}

load_config() {
    [[ -f "$CONFIG_FILE" ]] || die "Network configuration file not found: $CONFIG_FILE"
    source "$CONFIG_FILE"
    NETMASK="${NETMASK:-24}"
    local v
    for v in HOST_IP GATEWAY DNS_SERVER WAN_IFACE; do
        [[ -n "${!v}" ]] || die "$v is empty in $CONFIG_FILE"
    done
    [[ -e "/sys/class/net/$WAN_IFACE" ]] || die "WAN_IFACE=$WAN_IFACE: no such interface (see 'ip link')"
    command -v nmcli >/dev/null || die "NetworkManager is not installed (apt install network-manager)"
}

# Comment out WAN_IFACE's stanza in /etc/network/interfaces: its auto/allow-hotplug
# line, its iface line and the indented options under it.
release_from_ifupdown() {
    [[ -f "$IFACES_FILE" ]] || return 0
    grep -Eq "^[[:space:]]*(auto|allow-hotplug|iface)[[:space:]]+([^#]*[[:space:]])?${WAN_IFACE}([[:space:]]|$)" "$IFACES_FILE" ||
        return 0

    echo "[+] Handing ${WAN_IFACE} from ifupdown to NetworkManager"
    command -v ifdown >/dev/null && ifdown --force "$WAN_IFACE" 2>/dev/null
    [[ -f "${IFACES_FILE}.pre-nm" ]] || cp -p "$IFACES_FILE" "${IFACES_FILE}.pre-nm"
    awk -v ifc="$WAN_IFACE" '
        function names(  r) { for (r = 2; r <= NF; r++) if ($r == ifc) return 1; return 0 }
        # "auto lo eth0": keep the line for the other names
        /^[[:space:]]*(auto|allow-hotplug)[[:space:]]/ && names() {
            print "#" $0
            if (NF > 2) { line = $1; for (r = 2; r <= NF; r++) if ($r != ifc) line = line " " $r; print line }
            next
        }
        /^[[:space:]]*iface[[:space:]]/ { in_st = ($2 == ifc); if (in_st) { print "#" $0; next } }
        /^[^[:space:]#]/ { in_st = 0 }
        in_st && /^[[:space:]]+[^[:space:]]/ { print "#" $0; next }
        { print }
    ' "${IFACES_FILE}" > "${IFACES_FILE}.new" && mv "${IFACES_FILE}.new" "$IFACES_FILE" ||
        die "could not edit $IFACES_FILE"
    # NetworkManager reads ifupdown's list only at startup
    systemctl restart NetworkManager || die "could not restart NetworkManager"
    sleep 2
}

# The saved wifi connection whose SSID is WIFI_SSID (empty if none)
wifi_connection() {
    local uuid type
    while IFS=: read -r uuid type; do
        [[ "$type" == "802-11-wireless" ]] || continue
        if [[ "$(nmcli -g 802-11-wireless.ssid connection show "$uuid")" == "$WIFI_SSID" ]]; then
            echo "$uuid"
            return
        fi
    done < <(nmcli -g UUID,TYPE connection show)
}

do_apply() {
    release_from_ifupdown

    if nmcli -g GENERAL.STATE device show "$WAN_IFACE" 2>/dev/null | grep -q unmanaged; then
        die "NetworkManager does not manage $WAN_IFACE (check $IFACES_FILE and /etc/network/interfaces.d/)"
    fi

    local settings=(
        connection.interface-name "$WAN_IFACE"
        connection.autoconnect yes
        connection.autoconnect-priority 100
        ipv4.method manual
        ipv4.addresses "${HOST_IP}/${NETMASK}"
        ipv4.gateway "$GATEWAY"
        ipv4.dns "$DNS_SERVER"
        ipv4.ignore-auto-dns yes
        ipv6.method disabled
    )
    local conn

    if [[ -d "/sys/class/net/$WAN_IFACE/wireless" ]]; then
        [[ -n "${WIFI_SSID:-}" ]] || die "$WAN_IFACE is a wifi interface: set WIFI_SSID in $CONFIG_FILE"
        conn=$(wifi_connection)
        if [[ -z "$conn" ]]; then
            [[ -t 0 ]] || die "no saved connection for '$WIFI_SSID'; connect to it once (wifi picker), then run 'net config'"
            echo "[+] Connecting to '$WIFI_SSID' to save its password"
            nmcli --ask device wifi connect "$WIFI_SSID" ifname "$WAN_IFACE" ||
                die "could not connect to '$WIFI_SSID'"
            conn=$(wifi_connection)
            [[ -n "$conn" ]] || die "connected, but found no saved connection for '$WIFI_SSID'"
        fi
    else
        if nmcli -g UUID connection show "$PROFILE" >/dev/null 2>&1; then
            conn="$PROFILE"
        else
            nmcli connection add type ethernet con-name "$PROFILE" ifname "$WAN_IFACE" ||
                die "could not create the NetworkManager profile $PROFILE"
            conn="$PROFILE"
        fi
    fi

    echo "[+] Setting static IP ${HOST_IP}/${NETMASK} on ${WAN_IFACE} (gateway ${GATEWAY}, dns ${DNS_SERVER})"
    nmcli connection modify "$conn" "${settings[@]}" ||
        die "could not write the settings into NetworkManager connection $conn"
    nmcli --wait 30 connection up "$conn" ||
        die "NetworkManager could not bring up $conn on $WAN_IFACE (cable/signal? see 'journalctl -u NetworkManager')"

    echo "[+] Network configuration applied"
}

# ----------------------------------------------------------------------------------- #

check_root
case "$1" in
    apply)
        load_config
        do_apply
        ;;
    *)
        echo "Usage: $0 apply" >&2
        exit 1
        ;;
esac

exit 0
