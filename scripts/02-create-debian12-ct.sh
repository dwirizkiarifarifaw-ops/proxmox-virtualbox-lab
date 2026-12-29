#!/usr/bin/env bash
# Create a Debian 12 LXC container on Proxmox through the REST API.
# Runs on the Proxmox host (or anywhere with curl + python3 that can reach it).
#
# Env: PVE_HOST, PVE_USER (default root@pam), PVE_PASS (required).
# Optional: VMID, CT_NAME, CT_IP, CT_GW, CT_DNS, CT_DISK_GB, TEMPLATE.
set -euo pipefail

HOST=${PVE_HOST:-127.0.0.1:8006}
USER=${PVE_USER:-root@pam}
VMID=${VMID:-100}
CT_NAME=${CT_NAME:-debian12-ct}
CT_IP=${CT_IP:-10.0.2.100/24}
CT_GW=${CT_GW:-10.0.2.3}
CT_DNS=${CT_DNS:-192.168.18.1}
CT_DISK_GB=${CT_DISK_GB:-8}
TEMPLATE=${TEMPLATE:-debian-12-standard_12.12-1_amd64.tar.zst}
STORE_TMPL=${STORE_TMPL:-local}
STORE_ROOTFS=${STORE_ROOTFS:-local-lvm}

: "${PVE_PASS:?set PVE_PASS in the environment}"

BASE="https://${HOST}/api2/json"

jget() { python3 -c "import sys,json;print(json.load(sys.stdin)['data']['$1'])"; }

# --- 1. login ------------------------------------------------------------
resp=$(curl -sk -X POST "$BASE/access/ticket" -d "username=${USER}&password=${PVE_PASS}")
TICKET=$(printf '%s' "$resp" | jget ticket)
CSRF=$(printf '%s' "$resp" | jget CSRFPreventionToken)
COOKIE="PVEAuthCookie=${TICKET}"
echo "logged in as ${USER}"

# --- 2. template (download if missing) ------------------------------------
if curl -sk -H "Cookie: ${COOKIE}" "$BASE/nodes/pve/storage/${STORE_TMPL}/content" \
    | grep -q "vztmpl/${TEMPLATE}"; then
  echo "template ${TEMPLATE} already present"
else
  echo "downloading template ${TEMPLATE}..."
  upid=$(curl -sk -H "Cookie: ${COOKIE}" -H "CSRFPreventionToken: ${CSRF}" \
    -X POST "$BASE/nodes/pve/aplinfo" \
    --data-urlencode "template=${TEMPLATE}" \
    --data-urlencode "storage=${STORE_TMPL}" \
    --data-urlencode "url=https://download.proxmox.com/images/system/${TEMPLATE}" \
    | python3 -c 'import sys,json;print(json.load(sys.stdin)["data"])')
  echo "download task: ${upid}"
  while true; do
    st=$(curl -sk -H "Cookie: ${COOKIE}" "$BASE/nodes/pve/tasks/${upid}/status" \
      | python3 -c 'import sys,json;print(json.load(sys.stdin)["data"].get("status",""))')
    [ "$st" = "stopped" ] && break
    sleep 5
  done
  echo "template download done"
fi

# --- 3. create the container ----------------------------------------------
curl -sk -H "Cookie: ${COOKIE}" -H "CSRFPreventionToken: ${CSRF}" \
  -X POST "$BASE/nodes/pve/lxc" \
  --data "vmid=${VMID}" \
  --data "hostname=${CT_NAME}" \
  --data "ostemplate=${STORE_TMPL}:vztmpl/${TEMPLATE}" \
  --data "rootfs=${STORE_ROOTFS}:${CT_DISK_GB}" \
  --data "memory=2048" \
  --data "cores=2" \
  --data "swap=512" \
  --data "net0=name=eth0,bridge=vmbr0,ip=${CT_IP},gw=${CT_GW}" \
  --data "nameserver=${CT_DNS}" \
  --data "unprivileged=1" \
  --data "onboot=1" \
  --data "start=1"
echo
echo "container ${VMID} (${CT_NAME}) created and started"
echo "next: scripts/03-enable-ct-internet.sh to give it internet"