#nano /root/homelab-harden.sh
#sudo bash /root/homelab-harden.sh --user admin_name

#!/bin/bash
set -e

# ─────────────────────────────
# COLORS
# ─────────────────────────────
GREEN="\e[32m"
YELLOW="\e[33m"
RED="\e[31m"
RESET="\e[0m"

echo -e "${GREEN}🚀 Starting Homelab Hardening Script...${RESET}"

# ─────────────────────────────
# DEFAULTS & FLAGS
# ─────────────────────────────
# Default user is 'admin' for reusability; override with --user foo
ADMIN_USER="admin"

# PUBLIC_KEY=""
PUBLIC_KEY="PASTE HERE"

SKIP_FIREWALL=false

usage() {
  cat <<'EOF'
Usage: homelab-harden.sh [--user <name>] (--pubkey "<key>" | --pubkey-file <path>) [--skip-firewall]

Options:
  --user <name>           Admin username to create (default: admin)
  --pubkey "<key>"        Public key string to authorize for the admin user
  --pubkey-file <path>    Path to a public key file to authorize
  --skip-firewall         Skip UFW configuration
  -h, --help              Show this help

Notes:
- If PUBLIC_KEY is left empty in the script, you must pass --pubkey or --pubkey-file.
- Keep SSH keys to a single line when hardcoding in the script.
EOF
}

# Parse flags
while [[ $# -gt 0 ]]; do
  case "$1" in
    --user) ADMIN_USER="$2"; shift 2 ;;
    --pubkey) PUBLIC_KEY="$2"; shift 2 ;;
    --pubkey-file)
      if [[ -f "$2" ]]; then
        PUBLIC_KEY="$(cat "$2")"
      else
        echo -e "${RED}❌ ERROR: --pubkey-file '$2' not found.${RESET}"
        exit 1
      fi
      shift 2
      ;;
    --skip-firewall) SKIP_FIREWALL=true; shift ;;
    -h|--help) usage; exit 0 ;;
    *)
      echo -e "${YELLOW}⚠️ Unknown argument: '$1'${RESET}"
      usage
      exit 1
      ;;
  esac
done

# Sanity: must have a key either hardcoded or passed in
if [[ -z "$PUBLIC_KEY" ]]; then
  echo -e "${RED}❌ ERROR: No SSH public key provided.${RESET}"
  echo -e "${YELLOW}Tip:${RESET} Set PUBLIC_KEY in the script or pass --pubkey / --pubkey-file."
  usage
  exit 1
fi

# ─────────────────────────────
# ENV DETECTION
# ─────────────────────────────
IS_CONTAINER=false
if grep -qa container=lxc /proc/1/environ 2>/dev/null || \
   grep -qa docker /proc/1/cgroup 2>/dev/null || \
   [ -f /.dockerenv ]; then
   IS_CONTAINER=true
fi

# Detect OS family (Debian/Ubuntu vs RHEL-like)
ID="$(. /etc/os-release; echo "${ID}")" || ID="debian"
FAMILY="debian"
if [[ "$ID" =~ (rhel|rocky|almalinux|centos|fedora) ]]; then
  FAMILY="rhel"
fi

# ─────────────────────────────
# HELPERS
# ─────────────────────────────
ssh_service_restart() {
  if systemctl list-unit-files | grep -q '^ssh\.service'; then
    systemctl restart ssh
  elif systemctl list-unit-files | grep -q '^sshd\.service'; then
    systemctl restart sshd
  else
    systemctl restart ssh 2>/dev/null || systemctl restart sshd 2>/dev/null || true
  fi
}

ssh_service_reload() {
  if systemctl list-unit-files | grep -q '^ssh\.service'; then
    systemctl reload ssh
  elif systemctl list-unit-files | grep -q '^sshd\.service'; then
    systemctl reload sshd
  else
    systemctl reload ssh 2>/dev/null || systemctl reload sshd 2>/dev/null || true
  fi
}

wait_for_network() {
  echo -e "${GREEN}🌐 Checking network connectivity...${RESET}"
  for i in {1..20}; do
    if ping -c1 1.1.1.1 &>/dev/null || ping -c1 8.8.8.8 &>/dev/null; then
      echo -e "${GREEN}[✅] Network is up.${RESET}"
      return 0
    fi
    echo -e "${YELLOW}…waiting for network (try $i/20)…${RESET}"
    sleep 3
  done
  echo -e "${RED}❌ Network did not come up in time. Aborting to avoid partial hardening.${RESET}"
  exit 1
}

ensure_group_exists() {
  local g="$1"
  if ! getent group "$g" >/dev/null; then
    groupadd "$g"
  fi
}

# ─────────────────────────────
# CREATE ADMIN USER + SSH KEY
# ─────────────────────────────
if ! id "$ADMIN_USER" &>/dev/null; then
  echo -e "${YELLOW}👤 Creating admin user '${ADMIN_USER}'...${RESET}"
  adduser --disabled-password --gecos "" "$ADMIN_USER"
fi

# SSH dir + authorized_keys
mkdir -p /home/$ADMIN_USER/.ssh
chmod 700 /home/$ADMIN_USER/.ssh
# Append, don't overwrite; safe to rerun
if ! grep -qF "$PUBLIC_KEY" /home/$ADMIN_USER/.ssh/authorized_keys 2>/dev/null; then
  echo "$PUBLIC_KEY" >> /home/$ADMIN_USER/.ssh/authorized_keys
fi
chmod 600 /home/$ADMIN_USER/.ssh/authorized_keys
chown -R $ADMIN_USER:$ADMIN_USER /home/$ADMIN_USER/.ssh

# Merge root keys if present
if [ -f /root/.ssh/authorized_keys ]; then
  grep -v '^\s*$' /root/.ssh/authorized_keys >> /home/$ADMIN_USER/.ssh/authorized_keys || true
  sort -u /home/$ADMIN_USER/.ssh/authorized_keys -o /home/$ADMIN_USER/.ssh/authorized_keys || true
  chown $ADMIN_USER:$ADMIN_USER /home/$ADMIN_USER/.ssh/authorized_keys
  echo -e "${GREEN}[+] Root SSH keys merged into ${ADMIN_USER}'s authorized_keys (deduplicated).${RESET}"
fi

# ─────────────────────────────
# ENSURE SUDO + NOPASSWD
# ─────────────────────────────
echo -e "${GREEN}🧱 Ensuring sudo and passwordless privileges...${RESET}"

if [[ "$FAMILY" == "debian" ]]; then
  export DEBIAN_FRONTEND=noninteractive
  wait_for_network
  apt-get update -y
  apt-get install -y sudo
  # Prefer 'sudo' group; fallback to 'wheel'
  if getent group sudo >/dev/null; then
    usermod -aG sudo $ADMIN_USER
    SUDO_GROUP="sudo"
  else
    ensure_group_exists wheel
    usermod -aG wheel $ADMIN_USER
    SUDO_GROUP="wheel"
  fi
  mkdir -p /etc/sudoers.d
  echo "$ADMIN_USER ALL=(ALL) NOPASSWD:ALL" > /etc/sudoers.d/$ADMIN_USER
  chmod 440 /etc/sudoers.d/$ADMIN_USER
  visudo -cf /etc/sudoers.d/$ADMIN_USER >/dev/null || { echo -e "${RED}❌ sudoers validation failed.${RESET}"; exit 1; }
else
  wait_for_network
  (command -v dnf && dnf -y install sudo) || (command -v yum && yum -y install sudo)
  if getent group wheel >/dev/null; then
    usermod -aG wheel $ADMIN_USER
    SUDO_GROUP="wheel"
  else
    ensure_group_exists sudo
    usermod -aG sudo $ADMIN_USER
    SUDO_GROUP="sudo"
  fi
  mkdir -p /etc/sudoers.d
  echo "$ADMIN_USER ALL=(ALL) NOPASSWD:ALL" > /etc/sudoers.d/$ADMIN_USER
  chmod 440 /etc/sudoers.d/$ADMIN_USER
  visudo -cf /etc/sudoers.d/$ADMIN_USER >/dev/null || { echo -e "${RED}❌ sudoers validation failed.${RESET}"; exit 1; }
fi

# Verify passwordless sudo
if sudo -u $ADMIN_USER -n true 2>/dev/null; then
  echo -e "${GREEN}[✅] Passwordless sudo confirmed for $ADMIN_USER (group: ${SUDO_GROUP}).${RESET}"
else
  echo -e "${RED}[⚠️] Passwordless sudo test failed — please verify manually.${RESET}"
fi

# ─────────────────────────────
# SYSTEM UPDATE & PACKAGES
# ─────────────────────────────
echo -e "${GREEN}📦 Updating system and installing core packages...${RESET}"
if [[ "$FAMILY" == "debian" ]]; then
  apt-get update -y && apt-get upgrade -y
  apt-get install -y fail2ban ufw chrony rkhunter chkrootkit unattended-upgrades curl wget nano vim zip unzip
else
  (command -v dnf && dnf -y update) || (command -v yum && yum -y update)
  (command -v dnf && dnf -y install fail2ban chrony curl wget nano vim zip unzip) || \
  (command -v yum && yum -y install fail2ban chrony curl wget nano vim zip unzip)
  # ufw/rkhunter/chkrootkit may not exist on RHEL-like; skip silently if absent
fi

# ─────────────────────────────
# CONDITIONAL AUDITD (skip for containers)
# ─────────────────────────────
if [ "$IS_CONTAINER" = false ]; then
  echo -e "${GREEN}📊 Installing and enabling Auditd...${RESET}"
  if [[ "$FAMILY" == "debian" ]]; then
    apt-get install -y auditd audispd-plugins || true
  else
    (command -v dnf && dnf -y install audit) || (command -v yum && yum -y install audit) || true
  fi
  systemctl daemon-reload || true
  systemctl enable auditd 2>/dev/null || true
  systemctl restart auditd 2>/dev/null || true
else
  echo -e "${YELLOW}⚙️  Container detected — skipping Auditd.${RESET}"
fi

# ─────────────────────────────
# FAIL2BAN
# ─────────────────────────────
echo -e "${GREEN}🔒 Configuring Fail2Ban...${RESET}"
systemctl enable fail2ban 2>/dev/null || true
systemctl restart fail2ban 2>/dev/null || true

# ─────────────────────────────
# FIREWALL
# ─────────────────────────────
if [ "$SKIP_FIREWALL" = false ]; then
  if command -v ufw >/dev/null; then
    echo -e "${GREEN}🧱 Configuring UFW firewall...${RESET}"
    ufw --force reset
    ufw default deny incoming
    ufw default allow outgoing
    ufw allow 22/tcp comment "SSH"
    [[ -d /etc/pve ]] && ufw allow 8006/tcp comment "Proxmox Web UI"
    sleep 2
    ufw --force enable
  else
    echo -e "${YELLOW}[ℹ️] UFW not available on this OS family; skipping firewall.${RESET}"
  fi
else
  echo -e "${YELLOW}[⚙️] Skipping firewall (--skip-firewall).${RESET}"
fi

# ─────────────────────────────
# SSH HARDENING
# ─────────────────────────────
echo -e "${GREEN}🛡️  Hardening SSH...${RESET}"
SSH_CONF="/etc/ssh/sshd_config"
if [[ -f "$SSH_CONF" ]]; then
  cp "$SSH_CONF" "$SSH_CONF.bak"
  mkdir -p /etc/ssh/sshd_config.d
  # Write a conf.d drop-in (safer on modern Debian/Ubuntu; harmless elsewhere)
  cat >/etc/ssh/sshd_config.d/99-hardening.conf <<'CONF'
PasswordAuthentication no
PermitRootLogin no
PubkeyAuthentication yes
CONF
  # Also attempt to normalize the main file (for systems without conf.d include)
  sed -i 's/^\s*#\?\s*PasswordAuthentication.*/PasswordAuthentication no/' "$SSH_CONF" || true
  sed -i 's/^\s*#\?\s*PermitRootLogin.*/PermitRootLogin no/' "$SSH_CONF" || true
  sed -i 's/^\s*#\?\s*PubkeyAuthentication.*/PubkeyAuthentication yes/' "$SSH_CONF" || true
  ssh_service_reload || ssh_service_restart
else
  echo -e "${YELLOW}[ℹ️] SSH config not found; is OpenSSH server installed?${RESET}"
fi

# ─────────────────────────────
# AUTO SECURITY UPDATES
# ─────────────────────────────
echo -e "${GREEN}🔄 Enabling unattended upgrades...${RESET}"
systemctl enable unattended-upgrades 2>/dev/null || true
systemctl restart unattended-upgrades 2>/dev/null || true

# ─────────────────────────────
# TIME SYNC (Chrony)
# ─────────────────────────────
systemctl enable chrony 2>/dev/null || systemctl enable chronyd 2>/dev/null || true
systemctl restart chrony 2>/dev/null || systemctl restart chronyd 2>/dev/null || true

# ─────────────────────────────
# ROOTKIT CHECKERS (best-effort)
# ─────────────────────────────
if command -v rkhunter >/dev/null; then
  echo -e "${GREEN}🧬 Configuring RKHunter...${RESET}"
  sed -i 's|^WEB_CMD.*|WEB_CMD=""|' /etc/rkhunter.conf 2>/dev/null || true
  sed -i 's|^UPDATE_MIRRORS.*|UPDATE_MIRRORS=0|' /etc/rkhunter.conf 2>/dev/null || true
  sed -i 's|^MIRRORS_MODE.*|MIRRORS_MODE=0|' /etc/rkhunter.conf 2>/dev/null || true
  rkhunter --propupd >/dev/null 2>&1 || true
fi
if command -v systemctl >/dev/null && systemctl list-unit-files 2>/dev/null | grep -q '^chkrootkit\.timer'; then
  systemctl enable chkrootkit.timer 2>/dev/null || true
  systemctl start chkrootkit.timer 2>/dev/null || true
fi

# ─────────────────────────────
# FINAL STATUS
# ─────────────────────────────
IP_ADDR="$(hostname -I 2>/dev/null | awk '{print $1}')"
echo ""
echo -e "${GREEN}✅ Hardening completed on $(hostname)${RESET}"
echo "───────────────────────────────────────────────"
echo "• Admin user: $ADMIN_USER (SSH key-only, NOPASSWD sudo)"
echo "• Fail2Ban enabled"
if command -v ufw >/dev/null; then
  echo "• UFW: $(ufw status | head -n 1 2>/dev/null || echo 'unknown')"
else
  echo "• Firewall: skipped or not available"
fi
if [ "$IS_CONTAINER" = false ]; then
  echo "• Auditd: attempted/active"
else
  echo "• Auditd: skipped (container)"
fi
echo "• SSH hardened (no root login, no password)"
echo "• Auto security updates enabled"
echo "• Chrony time sync enabled"
echo "• Rootkit scanners configured (best-effort)"
echo "───────────────────────────────────────────────"
if [[ -n "$IP_ADDR" ]]; then
  echo -e "${YELLOW}🔑 Test login: ssh -i ~/.ssh/id_ed25519 $ADMIN_USER@${IP_ADDR}${RESET}"
else
  echo -e "${YELLOW}🔑 Test login: ssh -i ~/.ssh/id_ed25519 $ADMIN_USER@<SERVER_IP>${RESET}"
fi
