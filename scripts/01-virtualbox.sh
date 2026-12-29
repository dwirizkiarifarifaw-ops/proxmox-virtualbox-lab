#!/usr/bin/env bash
# Bring up the VirtualBox side of the lab: NAT network, port forwards, VM.
# Run in Git Bash on the Windows host. Edit the paths at the top first.
set -euo pipefail

VBM=${VBM:-"C:/Program Files/Oracle/VirtualBox/VBoxManage.exe"}
VM=${VM:-proxmox}
ISO=${ISO:-"G:/vm-lab/iso/proxmox-ve_9.3-1.iso"}
DISK=${DISK:-"G:/vm-lab/disk/proxmox-ve-9.3.vdi"}   # created below if missing

# --- NAT network + port forwards -----------------------------------------
"$VBM" natnetwork add --netname natnet1 --network "10.0.2.0/24" --dhcp on || true
"$VBM" natnetwork modify --netname natnet1 \
  --port-forward-4 "pve-web:tcp:[127.0.0.1]:8006:[10.0.2.3]:8006"
"$VBM" natnetwork modify --netname natnet1 \
  --port-forward-4 "pve-ssh:tcp:[127.0.0.1]:2223:[10.0.2.3]:22"
"$VBM" natnetwork modify --netname natnet1 \
  --port-forward-4 "ct-ssh:tcp:[127.0.0.1]:2222:[10.0.2.100]:22"

# --- VM -------------------------------------------------------------------
if ! "$VBM" showvminfo "$VM" &>/dev/null; then
  "$VBM" createvm --name "$VM" --ostype Debian_64 --register
fi
"$VBM" modifyvm "$VM" --memory 4096 --cpus 2 --nic1 natnetwork --nat-network1 natnet1
"$VBM" modifyvm "$VM" --boot1 dvd --boot2 disk --boot3 none --boot4 none
"$VBM" storagectl "$VM" --name SATA --add sata --controller IntelAhci
if [ ! -f "$DISK" ]; then
  "$VBM" createmedium disk --filename "$DISK" --size 32768 --format VDI
fi
"$VBM" storageattach "$VM" --storagectl SATA --port 0 --device 0 --type hdd --medium "$DISK"
"$VBM" storageattach "$VM" --storagectl SATA --port 1 --device 0 --type dvddrive --medium "$ISO"

# --- boot -----------------------------------------------------------------
"$VBM" startvm "$VM" --type headless

echo "VM '$VM' started headless. Finish the install, then:"
echo "  power off, eject the ISO (SATA DVD isn't hot-plug), start again."
echo "Web UI: https://127.0.0.1:8006/"