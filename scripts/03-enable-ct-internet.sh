#!/usr/bin/env bash
# Give the container internet by masquerading its traffic at the Proxmox host
# and pointing its gateway at the host instead of the NAT engine.
# Run on the Proxmox host as root. Idempotent.
set -euo pipefail

VMID=${VMID:-100}
CT_IP=${CT_IP:-10.0.2.100/24}
HOST_BRIDGE_IP=${HOST_BRIDGE_IP:-10.0.2.3}
BRIDGE=${BRIDGE:-vmbr0}

CT_ADDR="${CT_IP%/*}"

echo ">> enabling ip_forward"
sysctl -w net.ipv4.ip_forward=1 >/dev/null

echo ">> adding masquerade rule (idempotent)"
if ! iptables -t nat -C POSTROUTING -s "${CT_ADDR}/32" -o "$BRIDGE" -j MASQUERADE 2>/dev/null; then
  iptables -t nat -A POSTROUTING -s "${CT_ADDR}/32" -o "$BRIDGE" -j MASQUERADE
fi

echo ">> pointing container ${VMID} gateway at ${HOST_BRIDGE_IP}"
pct set "$VMID" -net0 "name=eth0,bridge=${BRIDGE},ip=${CT_IP},gw=${HOST_BRIDGE_IP}"

echo ">> applying the route now (no reboot)"
pct exec "$VMID" -- ip route replace default via "$HOST_BRIDGE_IP" dev eth0

echo "done. verify with: pct exec ${VMID} -- getent hosts deb.debian.org"
echo "note: runtime only. see docs/networking.md to persist it."