#!/usr/bin/env bash
# Tin Lobster Factory — single Proxmox floor script
#
# This is NOT Tin Lobster core. Core stays: any Ubuntu VM → bootstrap-tin-lobster.sh
# Factory *calls* core on the guest after stamping.
#
# Run ON the Proxmox host as root after installing Proxmox VE:
#   bash factory/proxmox-factory.sh --yes --ip 192.168.1.190/24 --gw 192.168.1.254
#   bash factory/proxmox-factory.sh --restamp --yes --ip 192.168.1.190/24 --gw 192.168.1.254
#   bash factory/proxmox-factory.sh --host-only --yes
#   bash factory/proxmox-factory.sh --bootstrap-only --yes --guest-ip 192.168.1.190
#
# Flow:
#   host prep → stamp Ubuntu guest → SSH → bootstrap-tin-lobster.sh
#   (openclaw onboard --install-daemon still needs a human / model key)
set -euo pipefail

# This script lives in <repo>/factory/ — prefer provisioning the same checkout
# onto the guest (keeps main fixes in lockstep with what you ran).
FACTORY_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${FACTORY_DIR}/.." && pwd)"

ASSUME_YES=0
MODE="all" # all | host-only | stamp-only | bootstrap-only
DOWNLOAD_CLOUDIMG=1
PATCH_NAG=1
SUITE=""
FORCE=0
RUN_BOOTSTRAP=1

VMID=100
VM_NAME=tin-lobster-01
MEMORY=4096
CORES=2
DISK=32G
BRIDGE=vmbr0
STORAGE=local-lvm
CIUSER=lobsteradmin
SSHKEYS=/root/.ssh/authorized_keys
SSH_IDENTITY=""
IPCONFIG="ip=dhcp"
GW=""
GUEST_IP=""
CLOUDIMG=/var/lib/vz/template/iso/ubuntu-24.04-cloudimg-amd64.img

BOT_USER=lobster
ACCESS_PROFILE=local-lan
SSH_CIDR=""
TIN_LOBSTER_GIT=""  # empty = copy REPO_ROOT to guest; or pass a git URL
BOOTSTRAP_EXTRA=()
SSH_WAIT_SECS=300

usage() {
  cat <<'USAGE'
Usage: proxmox-factory.sh [options]

Single factory-floor script for Proxmox mini-PCs / appliances.
Not part of Tin Lobster core design — see factory/README.md.

Default (mode=all):
  1) Proxmox host prep (free repos, optional UI nag quiet, cloud image)
  2) Stamp Ubuntu 24.04 cloud-init guest
  3) Wait for SSH, clone Tin Lobster, run bootstrap-tin-lobster.sh

Modes:
  (default)             Host prep + stamp + Tin Lobster bootstrap
  --host-only           Only free repos / nag / cloud image
  --stamp-only          Only create/start guest (no bootstrap)
  --bootstrap-only      Only SSH + Tin Lobster bootstrap (guest must exist)
  --restamp             Destroy VMID if present, stamp + bootstrap (skip host prep)

Host prep:
  --skip-cloudimg       Do not download Ubuntu cloud image
  --skip-nag-patch      Do not patch web UI subscription nag
  --suite <name>        Debian suite (default: from /etc/os-release)

Stamp:
  --vmid <id>           VMID (default: 100)
  --name <name>         Name (default: tin-lobster-01)
  --memory <mb>         Memory MB (default: 4096)
  --cores <n>           vCPUs (default: 2)
  --disk <size>         Disk e.g. 32G (default: 32G)
  --bridge <name>       Bridge (default: vmbr0)
  --storage <name>      Disk storage (default: local-lvm)
  --ciuser <user>       Cloud-init admin (default: lobsteradmin)
  --sshkeys <path>      Public keys to inject (default: /root/.ssh/authorized_keys)
  --ssh-identity <path> Private key for factory→guest SSH (default: auto)
  --ip <cidr>           Static IP e.g. 192.168.1.190/24 (default: dhcp)
  --gw <ip>             Gateway (required with --ip)
  --guest-ip <ip>       Guest IP override (else derived from --ip or discovery)
  --cloudimg <path>     Cloud image path
  --force               Destroy existing VMID before stamp

Tin Lobster bootstrap (on guest):
  --skip-bootstrap      Stop after guest is up (no Tin Lobster install)
  --bot-user <name>     Bot user (default: lobster)
  --access-profile <p>  local-lan|tailnet|cloud (default: local-lan)
  --ssh-cidr <cidr>     UFW SSH allow (default: guess from --ip or 192.168.0.0/16)
  --tin-lobster-git <url>  Git URL for guest (default: copy this checkout)
  --ssh-wait <secs>     Max wait for guest SSH (default: 300)

Common:
  --yes                 Non-interactive
  -h, --help            Help

Still manual after factory: openclaw onboard --install-daemon (classic; model/channel identity).
Node/OpenClaw floors come from bootstrap-tin-lobster.sh (admission 24.16+/26.1+;
warn below recommended security 24.24+/26.15.1+). Guest image: Ubuntu 24.04 LTS cloud.
USAGE
}

log() { printf '[proxmox-factory] %s\n' "$*"; }
die() { printf '[proxmox-factory] ERROR: %s\n' "$*" >&2; exit 1; }

while [[ $# -gt 0 ]]; do
  case "$1" in
    --yes) ASSUME_YES=1; shift ;;
    --host-only) MODE=host-only; RUN_BOOTSTRAP=0; shift ;;
    --stamp-only) MODE=stamp-only; RUN_BOOTSTRAP=0; shift ;;
    --bootstrap-only) MODE=bootstrap-only; RUN_BOOTSTRAP=1; shift ;;
    --restamp) MODE=stamp-only; FORCE=1; RUN_BOOTSTRAP=1; shift ;;
    --skip-bootstrap) RUN_BOOTSTRAP=0; shift ;;
    --skip-cloudimg) DOWNLOAD_CLOUDIMG=0; shift ;;
    --skip-nag-patch) PATCH_NAG=0; shift ;;
    --suite) SUITE="${2:-}"; shift 2 ;;
    --vmid) VMID="${2:-}"; shift 2 ;;
    --name) VM_NAME="${2:-}"; shift 2 ;;
    --memory) MEMORY="${2:-}"; shift 2 ;;
    --cores) CORES="${2:-}"; shift 2 ;;
    --disk) DISK="${2:-}"; shift 2 ;;
    --bridge) BRIDGE="${2:-}"; shift 2 ;;
    --storage) STORAGE="${2:-}"; shift 2 ;;
    --ciuser) CIUSER="${2:-}"; shift 2 ;;
    --sshkeys) SSHKEYS="${2:-}"; shift 2 ;;
    --ssh-identity) SSH_IDENTITY="${2:-}"; shift 2 ;;
    --ip) IPCONFIG="ip=${2:-}"; shift 2 ;;
    --gw) GW="${2:-}"; shift 2 ;;
    --guest-ip) GUEST_IP="${2:-}"; shift 2 ;;
    --cloudimg) CLOUDIMG="${2:-}"; shift 2 ;;
    --force) FORCE=1; shift ;;
    --bot-user) BOT_USER="${2:-}"; shift 2 ;;
    --access-profile) ACCESS_PROFILE="${2:-}"; shift 2 ;;
    --ssh-cidr) SSH_CIDR="${2:-}"; shift 2 ;;
    --tin-lobster-git) TIN_LOBSTER_GIT="${2:-}"; shift 2 ;;
    --ssh-wait) SSH_WAIT_SECS="${2:-}"; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) die "Unknown option: $1" ;;
  esac
done

need_host() { [[ "$MODE" == "all" || "$MODE" == "host-only" ]]; }
need_stamp() { [[ "$MODE" == "all" || "$MODE" == "stamp-only" ]]; }
need_bootstrap() {
  [[ "$RUN_BOOTSTRAP" == "1" ]] || return 1
  [[ "$MODE" == "all" || "$MODE" == "stamp-only" || "$MODE" == "bootstrap-only" ]]
}

[[ "$(id -u)" -eq 0 ]] || die "Run as root on the Proxmox host"
command -v pveversion >/dev/null 2>&1 || die "pveversion not found — is this a Proxmox host?"

# IPv4 helpers (fail before qm with a clear message)
is_ipv4() {
  local ip="$1"
  [[ "$ip" =~ ^([0-9]{1,3}\.){3}[0-9]{1,3}$ ]] || return 1
  local o
  IFS=. read -r a b c d <<<"$ip" || return 1
  for o in "$a" "$b" "$c" "$d"; do
    [[ "$o" =~ ^[0-9]+$ ]] || return 1
    ((10#$o >= 0 && 10#$o <= 255)) || return 1
  done
  return 0
}

if [[ "$IPCONFIG" != "ip=dhcp" ]]; then
  [[ -n "$GW" ]] || die "--gw required with --ip"
  # Strip accidental whitespace
  GW="${GW// /}"
  ip_spec="${IPCONFIG#ip=}"
  ip_spec="${ip_spec// /}"
  # Reject common mistakes early (Proxmox only says "invalid format")
  if [[ "$GW" == */* ]]; then
    die "--gw must be a bare IPv4 address (no CIDR). Got: ${GW}  — example: --gw 192.168.1.1"
  fi
  if ! is_ipv4 "$GW"; then
    die "--gw must be a valid IPv4 address. Got: ${GW}  — example: --gw 192.168.1.1 (not a hostname or placeholder)"
  fi
  if [[ "$ip_spec" != */* ]]; then
    die "--ip must be CIDR form host/mask. Got: ${ip_spec}  — example: --ip 192.168.1.249/24"
  fi
  guest_only="${ip_spec%%/*}"
  mask="${ip_spec#*/}"
  if ! is_ipv4 "$guest_only"; then
    die "--ip host part is not a valid IPv4. Got: ${ip_spec}"
  fi
  if ! [[ "$mask" =~ ^[0-9]+$ ]] || ((10#$mask < 1 || 10#$mask > 32)); then
    die "--ip prefix must be 1-32. Got: ${ip_spec}"
  fi
  IPCONFIG="ip=${guest_only}/${mask},gw=${GW}"
  if [[ -z "$GUEST_IP" ]]; then
    # ip=192.168.1.190/24,gw=... → 192.168.1.190
    GUEST_IP="$guest_only"
  fi
  if [[ -z "$SSH_CIDR" ]]; then
    # 192.168.1.190/24 → 192.168.1.0/24 rough: use /24 of guest
    local_ip="$GUEST_IP"
    IFS=. read -r a b c _ <<<"$local_ip" || true
    if [[ -n "${a:-}" && -n "${b:-}" && -n "${c:-}" ]]; then
      SSH_CIDR="${a}.${b}.${c}.0/24"
    fi
  fi
fi
[[ -n "$SSH_CIDR" ]] || SSH_CIDR="192.168.0.0/16"

if [[ "$ASSUME_YES" != "1" ]]; then
  printf '\nProxmox factory mode=%s host=%s stamp=%s bootstrap=%s force=%s\n' \
    "$MODE" \
    "$(need_host && echo yes || echo no)" \
    "$(need_stamp && echo yes || echo no)" \
    "$(need_bootstrap && echo yes || echo no)" \
    "$FORCE"
  printf 'Continue? [y/N] '
  read -r ans
  [[ "$ans" == "y" || "$ans" == "Y" ]] || die "Aborted"
fi

# ---------------------------------------------------------------------------
# Host prep
# ---------------------------------------------------------------------------
host_prep() {
  if [[ -z "$SUITE" ]]; then
    # Do not source os-release into this shell (NAME= clobbers VM vars).
    SUITE="$(. /etc/os-release; printf '%s' "${VERSION_CODENAME:-}")"
  fi
  [[ -n "$SUITE" ]] || die "Could not detect Debian suite; pass --suite trixie|bookworm"

  KEYRING=/usr/share/keyrings/proxmox-archive-keyring.gpg
  [[ -f "$KEYRING" ]] || die "Missing $KEYRING"

  log "Host: $(hostname) · $(pveversion | head -1) · suite=$SUITE"
  log "Disabling enterprise apt sources; enabling no-subscription"

  mkdir -p /etc/apt/sources.list.d
  for f in /etc/apt/sources.list.d/pve-enterprise.list \
           /etc/apt/sources.list.d/pve-enterprise.sources \
           /etc/apt/sources.list.d/ceph.list \
           /etc/apt/sources.list.d/ceph.sources; do
    if [[ -f "$f" ]]; then
      cp -a "$f" "${f}.bak.$(date +%Y%m%d%H%M%S)" 2>/dev/null || true
    fi
  done

  cat > /etc/apt/sources.list.d/pve-enterprise.sources <<EOF
# Disabled by tin-lobster proxmox-factory — free no-subscription repo in use
EOF

  cat > /etc/apt/sources.list.d/pve-no-subscription.sources <<EOF
Types: deb
URIs: http://download.proxmox.com/debian/pve
Suites: ${SUITE}
Components: pve-no-subscription
Signed-By: ${KEYRING}
EOF

  cat > /etc/apt/sources.list.d/ceph.sources <<EOF
# Disabled enterprise Ceph by tin-lobster proxmox-factory
EOF

  cat > /etc/apt/sources.list.d/ceph-no-subscription.sources <<EOF
Types: deb
URIs: http://download.proxmox.com/debian/ceph-squid
Suites: ${SUITE}
Components: no-subscription
Signed-By: ${KEYRING}
EOF

  for f in /etc/apt/sources.list.d/pve-enterprise.list /etc/apt/sources.list.d/ceph.list; do
    if [[ -f "$f" ]]; then
      sed -i 's/^deb /# deb /' "$f" || true
    fi
  done

  log "apt-get update (free repos)"
  if ! apt-get update 2>&1 | tee /tmp/tin-lobster-pve-apt-update.log | tail -20; then
    die "apt-get update failed — see /tmp/tin-lobster-pve-apt-update.log"
  fi
  if grep -E 'enterprise\.proxmox\.com|401 Unauthorized' /tmp/tin-lobster-pve-apt-update.log >/dev/null 2>&1; then
    die "Still hitting enterprise repos — check /etc/apt/sources.list.d/"
  fi
  log "Free repos OK"

  if [[ "$PATCH_NAG" == "1" ]]; then
    NAG=/usr/share/javascript/proxmox-widget-toolkit/proxmoxlib.js
    if [[ -f "$NAG" ]]; then
      if grep -q 'tin-lobster lab: free/no-subscription' "$NAG" 2>/dev/null; then
        log "UI nag already patched"
      else
        cp -a "$NAG" "${NAG}.bak.$(date +%Y%m%d%H%M%S)"
        if python3 - "$NAG" <<'PY'
import sys
from pathlib import Path
p = Path(sys.argv[1])
t = p.read_text()
start = t.find("checked_command: function (orig_cmd)")
end = t.find("assemble_field_data: function", start)
if start < 0 or end < 0:
    raise SystemExit("markers not found")
new = """checked_command: function (orig_cmd) {
            // tin-lobster lab: free/no-subscription — skip UI nag
            orig_cmd();
        },

        """
p.write_text(t[:start] + new + t[end:])
print("patched")
PY
        then
          systemctl restart pveproxy 2>/dev/null || true
          log "UI subscription nag suppressed (hard-refresh browser)"
        else
          log "WARN: nag patch skipped (toolkit layout changed)"
        fi
      fi
    else
      log "WARN: $NAG not found — skip nag patch"
    fi
  fi

  if [[ "$DOWNLOAD_CLOUDIMG" == "1" ]]; then
    if [[ -f "$CLOUDIMG" ]]; then
      log "Cloud image already present: $CLOUDIMG"
    else
      log "Downloading Ubuntu 24.04 cloud image → $CLOUDIMG"
      mkdir -p "$(dirname "$CLOUDIMG")"
      wget -O "$CLOUDIMG" \
        https://cloud-images.ubuntu.com/noble/current/noble-server-cloudimg-amd64.img
      log "Saved $CLOUDIMG"
    fi
  fi
}

# ---------------------------------------------------------------------------
# Stamp Ubuntu guest
# ---------------------------------------------------------------------------
stamp_vm() {
  command -v qm >/dev/null 2>&1 || die "qm not found"
  [[ -f "$CLOUDIMG" ]] || die "Cloud image missing: $CLOUDIMG (run without --skip-cloudimg, or pass --cloudimg)"
  [[ -f "$SSHKEYS" ]] || die "SSH keys file missing: $SSHKEYS (put your public key in root authorized_keys)"

  if qm status "$VMID" >/dev/null 2>&1; then
    if [[ "$FORCE" == "1" ]]; then
      log "Destroying existing VM $VMID (re-stamp)"
      qm stop "$VMID" >/dev/null 2>&1 || true
      for _ in $(seq 1 30); do
        qm status "$VMID" 2>/dev/null | grep -q stopped && break
        sleep 1
      done
      qm destroy "$VMID" --purge
    else
      die "VMID $VMID exists — pass --restamp or --force to destroy/recreate"
    fi
  fi

  log "Creating VM $VMID $VM_NAME (mem=${MEMORY} cores=${CORES} disk=${DISK} ip=${IPCONFIG})"
  qm create "$VMID" \
    --name "$VM_NAME" \
    --memory "$MEMORY" \
    --cores "$CORES" \
    --cpu host \
    --net0 "virtio,bridge=${BRIDGE},firewall=0" \
    --scsihw virtio-scsi-single \
    --ostype l26 \
    --agent enabled=1 \
    --serial0 socket \
    --vga serial0

  log "Importing cloud image..."
  qm importdisk "$VMID" "$CLOUDIMG" "$STORAGE"
  qm set "$VMID" --scsi0 "${STORAGE}:vm-${VMID}-disk-0,discard=on,ssd=1,iothread=1"
  qm set "$VMID" --boot order=scsi0
  qm set "$VMID" --ide2 "${STORAGE}:cloudinit"
  qm set "$VMID" --ciuser "$CIUSER"
  qm set "$VMID" --sshkeys "$SSHKEYS"
  qm set "$VMID" --ipconfig0 "$IPCONFIG"
  qm set "$VMID" --nameserver 1.1.1.1
  qm set "$VMID" --citype nocloud
  qm resize "$VMID" scsi0 "$DISK"
  qm cloudinit update "$VMID" >/dev/null 2>&1 || true

  log "Starting VM $VMID"
  qm start "$VMID"
}

# ---------------------------------------------------------------------------
# Guest SSH + Tin Lobster bootstrap
# ---------------------------------------------------------------------------
resolve_ssh_identity() {
  if [[ -n "$SSH_IDENTITY" ]]; then
    [[ -f "$SSH_IDENTITY" ]] || die "SSH identity not found: $SSH_IDENTITY"
    return 0
  fi
  local cand
  for cand in /root/.ssh/id_ed25519 /root/.ssh/id_rsa /root/.ssh/id_ecdsa; do
    if [[ -f "$cand" ]]; then
      SSH_IDENTITY="$cand"
      return 0
    fi
  done
  # Empty is OK — ssh may still work with default identities
  SSH_IDENTITY=""
}

ssh_guest() {
  local args=(
    -o BatchMode=yes
    -o StrictHostKeyChecking=accept-new
    -o UserKnownHostsFile=/var/tmp/tin-lobster-factory-known_hosts
    -o ConnectTimeout=8
    -o LogLevel=ERROR
  )
  if [[ -n "$SSH_IDENTITY" ]]; then
    args+=(-i "$SSH_IDENTITY")
  fi
  ssh "${args[@]}" "${CIUSER}@${GUEST_IP}" "$@"
}

discover_guest_ip() {
  if [[ -n "$GUEST_IP" ]]; then
    return 0
  fi
  log "Discovering guest IP (DHCP) via qemu-guest-agent…"
  local i json
  for i in $(seq 1 60); do
    if json="$(qm guest cmd "$VMID" network-get-interfaces 2>/dev/null)"; then
      GUEST_IP="$(python3 -c '
import json,sys
data=json.load(sys.stdin)
for nic in data:
  for a in nic.get("ip-addresses") or []:
    if a.get("ip-address-type")=="ipv4":
      ip=a.get("ip-address","")
      if ip and not ip.startswith("127."):
        print(ip); raise SystemExit
' <<<"$json" 2>/dev/null || true)"
      if [[ -n "$GUEST_IP" ]]; then
        log "Guest IP: $GUEST_IP"
        return 0
      fi
    fi
    sleep 5
  done
  die "Could not discover guest IP — pass --guest-ip or --ip"
}

wait_for_ssh() {
  resolve_ssh_identity
  discover_guest_ip
  # Re-stamp rotates guest host keys.
  rm -f /var/tmp/tin-lobster-factory-known_hosts
  ssh-keygen -R "${GUEST_IP}" -f /root/.ssh/known_hosts >/dev/null 2>&1 || true
  log "Waiting for SSH on ${CIUSER}@${GUEST_IP} (up to ${SSH_WAIT_SECS}s)…"
  local start now
  start="$(date +%s)"
  while true; do
    if ssh_guest 'echo tin-lobster-ssh-ok' >/dev/null 2>&1; then
      log "SSH ready"
      return 0
    fi
    now="$(date +%s)"
    if (( now - start > SSH_WAIT_SECS )); then
      die "Timed out waiting for SSH on ${GUEST_IP}"
    fi
    sleep 5
  done
}

bootstrap_tin_lobster() {
  wait_for_ssh
  log "Provisioning Tin Lobster on guest (bot=${BOT_USER} profile=${ACCESS_PROFILE} ssh-cidr=${SSH_CIDR})"
  resolve_ssh_identity

  if [[ -n "$TIN_LOBSTER_GIT" ]]; then
    log "Guest will git clone ${TIN_LOBSTER_GIT}"
    ssh_guest "bash -s" <<REMOTE
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive
sudo apt-get update -qq
sudo DEBIAN_FRONTEND=noninteractive apt-get install -y -qq git ca-certificates curl
rm -rf "\$HOME/tin-lobster"
git clone ${TIN_LOBSTER_GIT@Q} "\$HOME/tin-lobster"
REMOTE
  else
    [[ -f "${REPO_ROOT}/bootstrap-tin-lobster.sh" ]] || die "bootstrap-tin-lobster.sh missing under ${REPO_ROOT}"
    log "Copying this checkout to guest: ${REPO_ROOT} → ${CIUSER}@${GUEST_IP}:~/tin-lobster"
    ssh_guest 'rm -rf ~/tin-lobster && mkdir -p ~/tin-lobster'
    tar -C "${REPO_ROOT}" \
      --exclude .git \
      --exclude factory \
      -cf - . \
      | ssh_guest 'tar -C ~/tin-lobster -xf -'
  fi

  ssh_guest "bash -s" <<REMOTE
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive
if command -v debconf-set-selections >/dev/null 2>&1; then
  echo 'rkhunter rkhunter/apt_autogen boolean true' | sudo debconf-set-selections || true
  echo 'rkhunter rkhunter/cron_daily_run boolean false' | sudo debconf-set-selections || true
  echo 'rkhunter rkhunter/cron_db_update boolean false' | sudo debconf-set-selections || true
  echo 'postfix postfix/main_mailer_type select No configuration' | sudo debconf-set-selections || true
  echo 'postfix postfix/mailname string localhost' | sudo debconf-set-selections || true
fi
# QEMU guest agent: Proxmox sets --agent enabled=1 on the VM, but the Ubuntu
# cloud image does not install the in-guest daemon. Without this, qm guest exec
# / password resets from the host fail with "guest agent is not running".
sudo apt-get update -qq
sudo DEBIAN_FRONTEND=noninteractive apt-get install -y -qq qemu-guest-agent
sudo systemctl enable --now qemu-guest-agent || true

cd "\$HOME/tin-lobster"
[[ -f bootstrap-tin-lobster.sh ]] || { echo "missing bootstrap-tin-lobster.sh"; exit 1; }
sudo bash bootstrap-tin-lobster.sh \\
  --bot-user ${BOT_USER@Q} \\
  --admin-user ${CIUSER@Q} \\
  --access-profile ${ACCESS_PROFILE@Q} \\
  --ssh-cidr ${SSH_CIDR@Q} \\
  --yes
sudo -iu ${BOT_USER@Q} bash -lc 'grep -q npm-global ~/.profile 2>/dev/null || echo "export PATH=\\"\\\$HOME/.npm-global/bin:\\\$PATH\\"" >> ~/.profile' || true
if sudo -iu ${BOT_USER@Q} bash -lc 'export PATH="\$HOME/.npm-global/bin:\$PATH"; command -v openclaw && openclaw --version'; then
  echo BOOTSTRAP_OPENCLAW_OK
else
  echo BOOTSTRAP_OPENCLAW_MISSING
  exit 1
fi
REMOTE
  log "Tin Lobster bootstrap finished on ${GUEST_IP}"
  log "OpenClaw CLI is on the guest bot user PATH (~/.npm-global/bin)."
  # Best-effort: confirm guest agent answers from the host (non-fatal).
  if command -v qm >/dev/null 2>&1 && qm agent "$VMID" ping >/dev/null 2>&1; then
    log "QEMU guest agent: OK (qm agent ${VMID} ping)"
  else
    log "WARN: QEMU guest agent not answering yet — inside guest: sudo apt-get install -y qemu-guest-agent && sudo systemctl enable --now qemu-guest-agent"
  fi
  log "Next: ssh in → sudo -iu ${BOT_USER} → openclaw onboard --install-daemon"
}


# ---------------------------------------------------------------------------
# main
# ---------------------------------------------------------------------------
if need_host; then
  host_prep
fi
if need_stamp; then
  stamp_vm
fi
if need_bootstrap; then
  bootstrap_tin_lobster
fi

cat <<DONE

[proxmox-factory] Done (mode=$MODE bootstrap=$(need_bootstrap && echo yes || echo no)).

Guest: ${GUEST_IP:-unknown}  admin: ${CIUSER}  bot: ${BOT_USER}
Login: SSH keys only (no default password). Bot has no SSH.

How to log in (from this Proxmox host):
  ssh -i /root/.ssh/id_ed25519 ${CIUSER}@${GUEST_IP:-<guest-ip>}
  # if that key path is wrong: ls /root/.ssh/id_* and pass -i explicitly
  sudo -iu ${BOT_USER}
  export PATH="\$HOME/.npm-global/bin:\$PATH"

First-time OpenClaw (as ${BOT_USER}):
  openclaw --version
  node --version
  openclaw onboard --install-daemon
  openclaw doctor
  openclaw security audit
  openclaw dashboard

Optional password (after guest agent is up):
  qm agent ${VMID} ping
  qm guest exec ${VMID} -- bash -c 'echo "${CIUSER}:YOUR_PASS" | chpasswd'

Laptop SSH: your pubkey must be in /root/.ssh/authorized_keys *before* stamp
(or append it to ~${CIUSER}/.ssh/authorized_keys after logging in from Proxmox).

Re-stamp:
  bash factory/proxmox-factory.sh --restamp --yes --ip <guest/cidr> --gw <bare-ipv4>

Host prep only:
  bash factory/proxmox-factory.sh --host-only --yes

Bootstrap only:
  bash factory/proxmox-factory.sh --bootstrap-only --yes --guest-ip ${GUEST_IP:-x.x.x.x}
DONE
