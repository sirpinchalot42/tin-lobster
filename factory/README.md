# Tin Lobster Factory (Proxmox floor)

**This is not Tin Lobster core.**

| Piece | What it is |
|-------|------------|
| **Tin Lobster** (`bootstrap-tin-lobster.sh` at repo root) | Generic **Ubuntu VM/host shell** for OpenClaw. Hypervisor-agnostic. |
| **Factory** (this folder) | Optional **Proxmox appliance floor** — one script to prep the mini-PC, stamp a guest, and **run Tin Lobster bootstrap** on it. |

```text
[ factory/proxmox-factory.sh ]
  Proxmox host prep → Ubuntu guest stamp → SSH → bootstrap-tin-lobster.sh
                                                      │
                                                      ▼
                                               openclaw onboard  (you)
```

DIY without Proxmox: ignore this folder; use root bootstrap on any Ubuntu VM.

## One command (appliance)

On the **Proxmox host** as root (after Proxmox is installed and your SSH pubkey is in `/root/.ssh/authorized_keys`):

```bash
git clone https://github.com/sirpinchalot42/tin-lobster.git
cd tin-lobster

bash factory/proxmox-factory.sh --yes \
  --ip 192.168.1.190/24 --gw 192.168.1.254
```

That will:

1. Switch Proxmox to **free no-subscription** repos (and quiet the UI nag)
2. Ensure Ubuntu 24.04 cloud image is present
3. Create (or `--force` / `--restamp` replace) VM **tin-lobster-01**
4. SSH in as `lobsteradmin`, copy **this repo checkout**, run **`bootstrap-tin-lobster.sh`**

Still **manual**: `openclaw onboard` (model provider / channels / identity).

## Useful modes

```bash
# Full appliance again (wipe guest, re-bootstrap)
bash factory/proxmox-factory.sh --restamp --yes \
  --ip 192.168.1.190/24 --gw 192.168.1.254

# Host prep only
bash factory/proxmox-factory.sh --host-only --yes

# Stamp VM only (no Tin Lobster)
bash factory/proxmox-factory.sh --stamp-only --yes --force \
  --ip 192.168.1.190/24 --gw 192.168.1.254

# Bootstrap only (guest already running)
bash factory/proxmox-factory.sh --bootstrap-only --yes \
  --guest-ip 192.168.1.190 --ssh-cidr 192.168.1.0/24

# Full path but leave Ubuntu bare
bash factory/proxmox-factory.sh --yes --skip-bootstrap --ip ... --gw ...
```

## Defaults

| Setting | Default |
|---------|---------|
| VMID / name | 100 / tin-lobster-01 |
| Specs | 4G RAM, 2 vCPU, 32G |
| Admin | lobsteradmin (keys from root `authorized_keys`) |
| Bot | lobster |
| Access profile | local-lan |
| SSH allow CIDR | derived from `--ip` or `192.168.0.0/16` |
| Tin Lobster source | **this checkout** copied to guest (or `--tin-lobster-git <url>`) |

Factory→guest SSH uses `--ssh-identity` or `/root/.ssh/id_ed25519` / `id_rsa`.  
The matching **public** key must be in `--sshkeys` (default root `authorized_keys`).

## Boundary

- Core docs stay hypervisor-generic.
- Proxmox-only automation lives under `factory/` only.
- Factory **invokes** Tin Lobster; it does not redefine it.
