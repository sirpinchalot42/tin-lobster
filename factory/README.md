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
                                      openclaw onboard --install-daemon  (you)
```

DIY without Proxmox: ignore this folder; use root bootstrap on any Ubuntu VM.

## Interactive wizard (recommended first run)

Run **without** `--yes` on the Proxmox host:

```bash
bash factory/proxmox-factory.sh
```

You will be asked for:

| Prompt | Meaning |
|--------|---------|
| Guest hostname | Linux hostname inside the VM |
| VM name | Proxmox label |
| Admin user | SSH + sudo (default `lobsteradmin`) |
| Bot / personality user | Owns OpenClaw; **no SSH** (default `lobster`) |
| Static IP / gateway | Or DHCP |
| Admin password | Optional |

### Password security

- Input uses **hidden** `read -s` (not echoed).
- Secret stays **in memory only**, applied with `chpasswd` over SSH **stdin** (not on the remote argv).
- **Not** written into Proxmox cloud-init / `qm config` (those are readable on the host).
- Cleared before the script exits.
- Empty password = **SSH keys only** (still the preferred default).
- Automation: `--admin-password-fd N` (read once from that fd). Do **not** put passwords on the command line or in shell history.
- `--ask-password` + `--yes` is rejected (no safe TTY flow).

## One command (appliance)


On the **Proxmox host** as root (after Proxmox is installed and your SSH pubkey is in `/root/.ssh/authorized_keys`):

```bash
git clone https://github.com/sirpinchalot42/tin-lobster.git
cd tin-lobster

bash factory/proxmox-factory.sh --yes \
  --ip 192.168.1.190/24 --gw 192.168.1.254

`--ip` = guest **CIDR** (host/mask). `--gw` = gateway **bare IPv4 only** (no `/24`).
Discover gateway: `ip route | awk '/default/ {print $3; exit}'`.
```

That will:

1. Switch Proxmox to **free no-subscription** repos (and quiet the UI nag)
2. Ensure Ubuntu 24.04 cloud image is present
3. Create (or `--force` / `--restamp` replace) VM **tin-lobster-01**
4. SSH in as `lobsteradmin`, copy **this repo checkout**, run **`bootstrap-tin-lobster.sh`**

Still **manual**: `openclaw onboard --install-daemon` (classic path + daemon; model / channels / identity).
Fresh OpenClaw installs may also offer **Quick start** → dashboard; prefer classic on Tin Lobster.

**OpenClaw contract (via bootstrap, not reimplemented here):**

- Ubuntu **24.04** cloud guest (LTS)
- Node admission **24.16+** or **26.1+** (22/23/25 refused); NodeSource **24.x** default
- Recommended security floors **24.24.0+** / **26.15.1+** (bootstrap **warns** if below)
- `openclaw@latest` with npm `--allow-scripts=openclaw` when required
- After onboard: `openclaw doctor` · `openclaw security audit` · first backup
- Docs: https://docs.openclaw.ai/install/node · https://docs.openclaw.ai/start/onboarding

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

## QEMU guest agent

Factory enables the agent **on the Proxmox VM config**. The guest must also run
`qemu-guest-agent` (factory installs it during bootstrap). Until that service is
up, `qm guest exec` / host-side password reset will say the agent is not running.
Use SSH keys instead, or install/enable the package inside the guest once.

## Logging in after factory (keys, not passwords)

Cloud-init sets **no password** for the admin user. Password prompts will fail.

| User | How |
|------|-----|
| **lobsteradmin** | SSH with a **private key** whose public half was in Proxmox `/root/.ssh/authorized_keys` when the guest was stamped (or added later). |
| **lobster** | **No SSH.** After you are lobsteradmin: `sudo -iu lobster` |

From the **Proxmox host** (usual first login):

```bash
ssh -i /root/.ssh/id_ed25519 lobsteradmin@<guest-ip>
sudo -iu lobster
export PATH="$HOME/.npm-global/bin:$PATH"
```

From your **laptop**: your pubkey must be in that same `authorized_keys` file *before* stamp, or append it to `~lobsteradmin/.ssh/authorized_keys` once you can reach the guest from Proxmox.

Before first factory run on a vanilla host, ensure root has a keypair and the public key is authorized:

```bash
mkdir -p /root/.ssh && chmod 700 /root/.ssh
[ -f /root/.ssh/id_ed25519 ] || ssh-keygen -t ed25519 -N '' -f /root/.ssh/id_ed25519
grep -q "$(cat /root/.ssh/id_ed25519.pub)" /root/.ssh/authorized_keys 2>/dev/null ||   cat /root/.ssh/id_ed25519.pub >> /root/.ssh/authorized_keys
chmod 600 /root/.ssh/authorized_keys
# Also append your laptop pubkey so you can SSH without jumping through Proxmox.
```


## Boundary

- Core docs stay hypervisor-generic.
- Proxmox-only automation lives under `factory/` only.
- Factory **invokes** Tin Lobster; it does not redefine it.

## After factory (human)

```bash
ssh lobsteradmin@<guest-ip>
sudo -iu lobster
export PATH="$HOME/.npm-global/bin:$PATH"
openclaw onboard --install-daemon
openclaw doctor
openclaw security audit
openclaw dashboard
```

Gateway stays loopback/closed in UFW by default — good for a family “planning & remembering” bot.
Pair Telegram (or other channel) with allowlists; do not open the gateway to the public internet.
