#!/usr/bin/env bash
# Give every compose stack under DIR that uses network.conf's values a .env with them.
# Compose reads a stack's .env on its own (sudo included), so a hand-run `docker compose`
# gets the values too. Prints the compose file of each stack it wrote, for callers that
# then restart those stacks. Run by install_env.sh and `net config`.
#
#   compose-env.sh [DIR] [CONFIG]    defaults: ~/dockers  /etc/network.conf
set -u
umask 077    # the .env files: same values as the root-only network.conf

# The network.conf variables a compose file may use. Add new ones here only.
VARS=(DNS_SERVER HOST_IP GATEWAY NETMASK WAN_IFACE)

dir="${1:-$HOME/dockers}"
config="${2:-/etc/network.conf}"

# /etc/network.conf is root-only (600)
if [[ -r "$config" ]]; then
	conf=$(<"$config")
else
	conf=$(sudo cat "$config") || { echo "[!] ERROR: cannot read $config" >&2; exit 1; }
fi
source <(printf '%s\n' "$conf")
NETMASK="${NETMASK:-24}"

uses=$(IFS='|'; echo "\\\$\\{?(${VARS[*]})\\}?")

for stack in "$dir"/*/; do
	compose_file=""
	for f in docker-compose.yaml docker-compose.yml compose.yaml compose.yml; do
		[[ -f "$stack$f" ]] && { compose_file="$stack$f"; break; }
	done
	[[ -n "$compose_file" ]] || continue
	grep -qE "$uses" "$compose_file" || continue

	{
		echo "# Written by scripts/compose-env.sh from network.conf; change it with 'net config'"
		for v in "${VARS[@]}"; do echo "$v=${!v:-}"; done
	} > "${stack}.env" || { echo "[!] ERROR: cannot write ${stack}.env" >&2; exit 1; }
	echo "$compose_file"
done
