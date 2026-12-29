# Troubleshooting notes

## German QWERTZ console keymap

The Proxmox installer defaults to a German keymap. The keys that matter when you're typing an email or password:

- `@` is `AltGr+Q`
- `y` and `z` are swapped
- most punctuation moves around

Pick US English in the wizard if you want to avoid this. If you already installed with German, the console keeps the German layout after boot.

## Resetting a lost root password (GRUB)

1. Reboot, and at the GRUB menu press a key to stop the countdown.
2. Select the first entry and press `e`.
3. Find the line that starts with `linux`. At the end of it, add a space then `rw init=/bin/bash`.
4. Press `Ctrl+X` to boot.
5. You land in a root shell. Run `passwd` and set a new password, then `sync`.
6. Reset the VM. The shell is acting as init here, so there's no clean shutdown to run.

On the German console the characters in `init=/bin/bash` are all reachable, but `=` is a shifted key and `/` is `Shift+7`. Type slowly.

## Self-signed certificate

The web UI uses a self-signed cert by default, so `https://127.0.0.1:8006/` trips a browser warning. Click through and proceed. From curl, use `-k`:

```bash
curl -sk https://127.0.0.1:8006/api2/json/version
```

If you want a real cert, Proxmox accepts custom certs under `/etc/pve/local/pve-ssl.pem`, but for a local lab the self-signed one is fine.

## Every API POST needs a CSRF token

The login step returns both a ticket and a `CSRFPreventionToken`:

```bash
curl -sk -X POST https://HOST:8006/api2/json/access/ticket \
  -d "username=root@pam&password=..."
# { "data": { "ticket": "...", "CSRFPreventionToken": "..." } }
```

GETs only need the cookie. POSTs and PUTs (create a container, download a template) silently do nothing or 403 unless you also send the token:

```bash
curl -sk -H "Cookie: PVEAuthCookie=$TICKET" \
  -H "CSRFPreventionToken: $CSRF" \
  -X POST https://HOST:8006/api2/json/nodes/pve/lxc ...
```

If a POST returns an empty body with no error, check that header first.

## SSH "Connection timed out during banner exchange"

Symptom: `ssh root@127.0.0.1 -p 2222` (the container port forward) hangs and dies with a banner timeout. The container's sshd is fine and listening.

This is the same ARP problem from `docs/networking.md`. The NAT engine forwards to `10.0.2.100` but can't complete the ARP, so the connection half-opens and never gets a banner. Apply the masquerade fix and port 2222 starts working.

Debugging tip: SSH into the Proxmox host (port 2223) instead, which works because it's the guest NIC's own MAC, and run `pct exec 100 -- ...` to inspect the container from the inside.

## SSH from Windows without sshpass

Git Bash on Windows ships an OpenSSH client but no `sshpass`, and `paramiko` and `pexpect` aren't around either. To script a password login, use `SSH_ASKPASS`:

```bash
printf '#!/usr/bin/env bash\necho "YOURPASSWORD"\n' > /tmp/askpass
chmod +x /tmp/askpass
SSH_ASKPASS="/tmp/askpass" SSH_ASKPASS_REQUIRE=force \
  ssh -o PubkeyAuthentication=no root@127.0.0.1 -p 2223 'hostname'
```

Use a key instead if you can; the askpass trick is for machines where you can't.