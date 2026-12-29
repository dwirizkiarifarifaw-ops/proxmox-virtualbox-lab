# Scripts

Run order matters: `01-virtualbox.sh` on Windows, then `02-create-debian12-ct.sh`
and `03-enable-ct-internet.sh` on the Proxmox host (or over SSH into it).

## Env vars

| Script | Vars |
| --- | --- |
| `01-virtualbox.sh` | `VBM`, `VM`, `ISO`, `DISK` |
| `02-create-debian12-ct.sh` | `PVE_HOST`, `PVE_USER` (default `root@pam`), `PVE_PASS` (required), `VMID`, `CT_NAME`, `CT_IP`, `CT_GW`, `CT_DNS`, `CT_DISK_GB`, `TEMPLATE` |
| `03-enable-ct-internet.sh` | `VMID`, `CT_IP`, `HOST_BRIDGE_IP`, `BRIDGE` |

`PVE_PASS` is read from the environment and never written to disk. Don't commit it.

## SSH from Windows

Git Bash ships OpenSSH but no `sshpass`. To script a password login, use an
askpass helper:

```bash
printf '#!/usr/bin/env bash\necho "$SSH_PW"\n' > /tmp/askpass
chmod +x /tmp/askpass
SSH_ASKPASS=/tmp/askpass SSH_ASKPASS_REQUIRE=force \
  ssh -o PubkeyAuthentication=no root@127.0.0.1 -p 2223 'hostname'
```

Prefer an SSH key when you can.