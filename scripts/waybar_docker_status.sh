#!/bin/bash
# Waybar firewall docker status
# Returns JSON: {"text": "icon", "class": "on|off|unknown", "tooltip": "..."}

# Written by firewall.sh (`write_state`); world-readable, so no privileges needed
d=$(sed -n 's/^docker=//p' /run/firewall.state 2>/dev/null | tr -d '[:space:]')

case "$d" in
    1) icon="󰀂" ; class="off" ; tooltip="Docker internet: ON"  ;;
    0) icon="󰒄" ; class="on"  ; tooltip="Docker internet: OFF" ;;
    *) icon="󰛵" ; class="unknown" ; tooltip="Docker internet: unknown" ;;
esac

echo "{\"text\": \"${icon}\", \"class\": \"${class}\", \"tooltip\": \"${tooltip}\"}"
