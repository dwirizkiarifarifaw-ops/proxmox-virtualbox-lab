# Why the container has no internet (VirtualBox NAT and ARP)

## Symptom

Container 100 boots, eth0 comes up with `10.0.2.100/24`, sshd listens on port 22, and the Proxmox host can ping the container. But from inside the container:

- `ping 10.0.2.1` (the NAT gateway) loses 100%
- `ping 8.8.8.8` loses 100%
- `getent hosts deb.debian.org` returns nothing

The container is up but isolated.

## Diagnosis

Look at the neighbor table inside the container:

```bash
pct exec 100 -- ip neigh
# 10.0.2.3 dev eth0 lladdr 08:00:27:16:66:49 STALE   <- the host, fine
# 10.0.2.1 dev eth0 FAILED                            <- the gateway, broken
```

The host itself sees the gateway fine:

```bash
ip neigh | grep 10.0.2.1
# 10.0.2.1 dev vmbr0 lladdr 52:54:00:12:35:00 REACHABLE
```

The difference: the host's MAC is the guest NIC's own MAC, and the container's MAC isn't. Run tcpdump while the container pings the gateway:

```bash
# on the Proxmox host
tcpdump -i vmbr0 -n -e arp or icmp
```

You see the container's ARP request for `10.0.2.1` leave the bridge, but no ARP reply ever comes back.

## Root cause

The container's veth has its own MAC. VirtualBox's NAT engine holds an ARP mapping for the guest NIC's own MAC only. When a frame with a foreign source MAC asks for the gateway, the NAT engine just doesn't respond. The host's own traffic works because it uses the NIC MAC.

This is a VirtualBox nested-networking limit, not a Proxmox or LXC bug. It also isn't fixed by promiscuous mode:

```bash
VBoxManage controlvm proxmox nicpromisc1 allow-all   # doesn't help
```

Promiscuous mode relaxes receive filtering on the emulated NIC. The problem here is on the NAT engine's send side; it never emits the reply at all.

## Fix: route through the Proxmox host

Stop expecting the NAT engine to talk to a second MAC. Make the container use the Proxmox host as its gateway and masquerade its traffic:

```bash
sysctl -w net.ipv4.ip_forward=1
iptables -t nat -A POSTROUTING -s 10.0.2.100/32 -o vmbr0 -j MASQUERADE
pct set 100 -net0 name=eth0,bridge=vmbr0,ip=10.0.2.100/24,gw=10.0.2.3
pct exec 100 -- ip route replace default via 10.0.2.3 dev eth0   # apply now, no reboot
```

After this, outbound traffic from the container is source-NAT'd to the host's address and leaves on the NIC MAC that VirtualBox already understands. DNS resolves, HTTP works, ping works.

## Making it survive a reboot

The commands above are runtime-only. To survive a host or container reboot:

1. Persist the sysctl:
   ```bash
   echo "net.ipv4.ip_forward=1" > /etc/sysctl.d/99-pve-ct-forward.conf
   ```
2. Add the masquerade rule as a systemd oneshot:
   ```ini
   [Unit]
   Description=NAT masquerade for LXC container 100
   After=network-online.target
   Wants=network-online.target

   [Service]
   Type=oneshot
   RemainAfterExit=yes
   ExecStart=/bin/sh -c "iptables -t nat -C POSTROUTING -s 10.0.2.100/32 -o vmbr0 -j MASQUERADE 2>/dev/null || iptables -t nat -A POSTROUTING -s 10.0.2.100/32 -o vmbr0 -j MASQUERADE"

   [Install]
   WantedBy=multi-user.target
   ```
3. The `pct set` command writes the gateway into the container config, which persists. Just make sure it ran.

Then a `pct reboot 100` (or a full reboot) comes back with internet.

## Why not NAT mode or bridged mode instead

NAT Network was chosen because it gives port forwards without Windows firewall edits. Bridged mode would give the container a real LAN MAC and sidestep all of this, but it changes the Proxmox host's IP and ties the lab to whatever network the Windows box is on. The masquerade fix keeps the lab self-contained on `127.0.0.1`.