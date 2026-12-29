# Proxmox on VirtualBox with an LXC container

A working lab setup: Proxmox VE inside a VirtualBox VM on a Windows host, with a Debian 12 LXC container on top. The docs make the happy path look easy, but the install has a few tripwires: a German console keymap by default, a self-signed web cert, and a VirtualBox networking quirk that keeps the container off the internet. This repo is the version with those solved.

## What you get

Proxmox VE 9.3.1 booted headless in a VirtualBox VM called `proxmox`. A NAT network (`natnet1`) with port forwards so the web UI and SSH are plain `127.0.0.1` ports on Windows. Container 100: Debian 12 "bookworm", 2 vCPU, 2 GB RAM, 8 GB of disk, unprivileged, static IP `10.0.2.100/24`, with working internet.

## Topology

    Windows host
     └─ VirtualBox VM "proxmox"  (Proxmox VE 9.3, NIC on NAT network natnet1)
         ├─ vmbr0: 10.0.2.3/24                      the Proxmox host
         └─ CT 100 "debian12-ct": 10.0.2.100/24     bridged to vmbr0, internet via masquerade

    Port forwards on natnet1 (all bound to 127.0.0.1 on Windows):
        8006 -> 10.0.2.3:8006     Proxmox web UI
        2223 -> 10.0.2.3:22       SSH to the Proxmox host
        2222 -> 10.0.2.100:22     SSH to the container

## What you need

Windows 10 or 11 with VirtualBox, the Proxmox VE 9.3 ISO, and about 32 GB of disk for the VM. Proxmox plus one container template runs under 10 GB used.

## 1. VM, NAT network, port forwards

The commands are in `scripts/01-virtualbox.sh`. The important ones:

```bash
VBoxManage natnetwork add --netname natnet1 --network "10.0.2.0/24" --dhcp on
VBoxManage natnetwork modify --netname natnet1 \
  --port-forward-4 "pve-web:tcp:[127.0.0.1]:8006:[10.0.2.3]:8006"
VBoxManage natnetwork modify --netname natnet1 \
  --port-forward-4 "pve-ssh:tcp:[127.0.0.1]:2223:[10.0.2.3]:22"
VBoxManage natnetwork modify --netname natnet1 \
  --port-forward-4 "ct-ssh:tcp:[127.0.0.1]:2222:[10.0.2.100]:22"
```

Bind the forwards to `127.0.0.1` so the lab stays off the LAN.

Two install notes that cost me time:

- The console comes up with a German QWERTZ keymap, so `@` is `AltGr+Q` and `y` and `z` are swapped. Pick US in the wizard if you prefer; I left it German and typed around it.
- After the install reboots, eject the ISO before the next boot or you land back in the installer. The SATA DVD slot isn't hot-plug, so power the VM off first, eject, then boot again.

## 2. Web UI and the root password

The UI is at `https://127.0.0.1:8006/`. It uses a self-signed certificate, so your browser warns. Expected, not broken.

If you forget the root password you can reset it without reinstalling: stop the GRUB countdown, press `e` on the first entry, add ` rw init=/bin/bash` to the end of the line that starts with `linux`, then `Ctrl+X` and run `passwd`. Step by step, including the German keymap dance, is in `docs/troubleshooting.md`.

## 3. Create the container

All of it goes through the REST API with a login ticket and a CSRF token. `scripts/02-create-debian12-ct.sh` does login, template download, and the create call. Set `PVE_HOST`, `PVE_USER`, and `PVE_PASS` in the environment before running it. Defaults to VMID 100, static IP `10.0.2.100/24`, gateway `10.0.2.3` (the Proxmox host, not the NAT gateway; see the next section).

The container is created with `unprivileged=1`. Proxmox logs a warning about systemd nesting; it's harmless for a basic container.

## 4. Networking: the container can't reach the internet, and why

The container boots and `sshd` listens, and the host can ping it. But the container can't reach anything outside. The failure is ARP, and it's specific to VirtualBox.

The container's veth interface has its own MAC address. When the container asks for its gateway's MAC, VirtualBox's NAT engine never replies to that MAC; it only answers the guest NIC's own MAC. So the gateway stays `FAILED` in `ip neigh` forever and the container sits isolated while the Proxmox host itself has fine internet.

`VBoxManage controlvm proxmox nicpromisc1 allow-all` does not fix this. I tried. The ARP requests still leave the NIC, and the replies still never come back.

The fix is to stop asking VirtualBox to route a second MAC and route through the Proxmox host instead:

```bash
sysctl -w net.ipv4.ip_forward=1
iptables -t nat -A POSTROUTING -s 10.0.2.100/32 -o vmbr0 -j MASQUERADE
pct set 100 -net0 name=eth0,bridge=vmbr0,ip=10.0.2.100/24,gw=10.0.2.3
```

That points the container's gateway at the Proxmox host (`10.0.2.3`) and masquerades its traffic out `vmbr0`. `scripts/03-enable-ct-internet.sh` does the same thing and is safe to rerun. The full writeup is in `docs/networking.md`.

Honesty note: those three commands fix it for the current boot. A reboot of the host or container drops it, because nothing makes them persist. To make it stick, add `net.ipv4.ip_forward=1` to `/etc/sysctl.d/`, put the masquerade rule in a systemd oneshot, and confirm the `pct set` gateway change is in the container config. That step is documented in `docs/networking.md` and left as an exercise because it reboots the container.

## 5. Verify

```bash
pct status 100                       # running
pct exec 100 -- ss -ltn | grep :22   # sshd listening
pct exec 100 -- getent hosts deb.debian.org      # DNS resolves
pct exec 100 -- wget -q -O /dev/null http://deb.debian.org/   # HTTP works
pct exec 100 -- ping -c2 8.8.8.8     # outbound works
```

## Scripts

| Path | Runs on | Purpose |
| --- | --- | --- |
| `scripts/01-virtualbox.sh` | Windows, Git Bash | NAT network, port forwards, VM, ISO, boot |
| `scripts/02-create-debian12-ct.sh` | Proxmox host | login, template download, create CT 100 |
| `scripts/03-enable-ct-internet.sh` | Proxmox host | masquerade plus gateway fix |

## Troubleshooting

`docs/troubleshooting.md` covers the German keymap, the GRUB password reset, the self-signed cert, why every API POST needs a CSRF token, and the SSH "banner exchange" timeout that appeared before the networking fix.

## Safety

No passwords, tokens, or keys live in this repo. Scripts read `PVE_PASS` from the environment and never commit it. Port forwards bind to `127.0.0.1`, so the lab is local to the Windows machine.