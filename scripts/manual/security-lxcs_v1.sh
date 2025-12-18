#nano /root/homelab-harden.sh
#chmod +x /root/homelab-harden.sh
#sudo bash /root/homelab-harden.sh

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
# CONFIG
# ─────────────────────────────
ADMIN_USER="admin"
PUBLIC_KEY="PASTE YOUR PUBLIC KEY"
SKIP_FIREWALL=false

# ─────────────────────────────
# FLAGS
# ─────────────────────────────
for arg in "$@"; do
  case $arg in
    --skip-firewall)
      SKIP_FIREWALL=true
      echo -e "${YELLOW}[⚙️] Firewall configuration will be skipped.${RESET}"
      ;;
  esac
done

# ─────────────────────────────
# SANITY CHECK
# ─────────────────────────────
if [[ -z "$PUBLIC_KEY" || "$PUBLIC_KEY" == "PASTE_YOUR_PUBLIC_KEY_HERE" ]]; then
  echo -e "${RED}❌ ERROR: You must paste your public key before running this script.${RESET}"
  exit 1
fi

# Detect if running inside LXC or Docker (for auditd skip)
IS_CONTAINER=false
if grep -qa container=lxc /proc/1/environ 2>/dev/null || \
   grep -qa docker /proc/1/cgroup 2>/dev/null || \
   [ -f /.dockerenv ]; then
   IS_CONTAINER=true
fi

# ─────────────────────────────
# CREATE ADMIN USER
# ─────────────────────────────
if ! id "$ADMIN_USER" &>/dev/null; then
  echo -e "${YELLOW}👤 Creating admin user...${RESET}"
  adduser --disabled-password --gecos "" "$ADMIN_USER"
  usermod -aG sudo,users "$ADMIN_USER"
fi

# Setup SSH key for admin
mkdir -p /home/$ADMIN_USER/.ssh
chmod 700 /home/$ADMIN_USER/.ssh
echo "$PUBLIC_KEY" > /home/$ADMIN_USER/.ssh/authorized_keys
chmod 600 /home/$ADMIN_USER/.ssh/authorized_keys
chown -R $ADMIN_USER:$ADMIN_USER /home/$ADMIN_USER/.ssh

# ─────────────────────────────
# ENSURE SUDO AND PASSWORDLESS ACCESS
# ─────────────────────────────
echo -e "${GREEN}🧱 Ensuring sudo and passwordless privileges...${RESET}"

# Install sudo if missing
if ! command -v sudo &>/dev/null; then
  echo "[+] Installing sudo..."
  apt update -y && apt install -y sudo
fi

# Ensure admin is in sudo group
usermod -aG sudo $ADMIN_USER 2>/dev/null || true

# Configure NOPASSWD sudo
echo "$ADMIN_USER ALL=(ALL) NOPASSWD:ALL" > /etc/sudoers.d/$ADMIN_USER
chmod 440 /etc/sudoers.d/$ADMIN_USER

# Copy root SSH key to admin (for key-based parity)
if [ -f /root/.ssh/authorized_keys ]; then
  mkdir -p /home/$ADMIN_USER/.ssh
  cp /root/.ssh/authorized_keys /home/$ADMIN_USER/.ssh/ 2>/dev/null || true
  chown -R $ADMIN_USER:$ADMIN_USER /home/$ADMIN_USER/.ssh
  chmod 700 /home/$ADMIN_USER/.ssh
  chmod 600 /home/$ADMIN_USER/.ssh/authorized_keys
  echo "[+] Root SSH key copied to admin."
fi

# Verify sudo access works
if sudo -u $ADMIN_USER -n true 2>/dev/null; then
  echo -e "${GREEN}[✅] Passwordless sudo confirmed for $ADMIN_USER.${RESET}"
else
  echo -e "${RED}[⚠️] Passwordless sudo test failed — please verify manually.${RESET}"
fi

# ─────────────────────────────
# SYSTEM UPDATE & PACKAGES
# ─────────────────────────────
echo -e "${GREEN}📦 Updating system and installing core packages...${RESET}"
apt update -y && apt upgrade -y
apt install -y fail2ban ufw chrony rkhunter chkrootkit unattended-upgrades curl wget nano vim zip unzip

# ─────────────────────────────
# CONDITIONAL AUDITD (SKIP IN LXC/DOCKER)
# ─────────────────────────────
if [ "$IS_CONTAINER" = false ]; then
  echo -e "${GREEN}📊 Installing and enabling Auditd...${RESET}"
  apt install -y auditd audispd-plugins
  systemctl enable auditd || echo "[ℹ️] auditd enable failed, will retry later"
  systemctl restart auditd || echo "[ℹ️] auditd not available, skipping..."
else
  echo -e "${YELLOW}⚙️  Container detected — skipping Auditd installation.${RESET}"
fi

# ─────────────────────────────
# FAIL2BAN
# ─────────────────────────────
echo -e "${GREEN}🔒 Configuring Fail2Ban...${RESET}"
systemctl enable fail2ban
systemctl restart fail2ban

# ─────────────────────────────
# FIREWALL (optional skip)
# ─────────────────────────────
if [ "$SKIP_FIREWALL" = false ]; then
  echo -e "${GREEN}🧱 Configuring UFW firewall...${RESET}"
  ufw --force reset
  ufw default deny incoming
  ufw default allow outgoing
  ufw allow 22/tcp comment "SSH"
  [[ -d /etc/pve ]] && ufw allow 8006/tcp comment "Proxmox Web UI"
  ufw --force enable
else
  echo -e "${YELLOW}[⚙️] Skipping firewall configuration (--skip-firewall flag detected).${RESET}"
fi

# ─────────────────────────────
# SSH HARDENING
# ─────────────────────────────
echo -e "${GREEN}🛡️  Hardening SSH...${RESET}"
SSH_CONF="/etc/ssh/sshd_config"
cp "$SSH_CONF" "$SSH_CONF.bak"
sed -i 's/^#\?PasswordAuthentication.*/PasswordAuthentication no/' "$SSH_CONF"
sed -i 's/^#\?PermitRootLogin.*/PermitRootLogin no/' "$SSH_CONF"
sed -i 's/^#\?PubkeyAuthentication.*/PubkeyAuthentication yes/' "$SSH_CONF"
systemctl restart ssh || systemctl restart sshd

# ─────────────────────────────
# AUTO SECURITY UPDATES
# ─────────────────────────────
echo -e "${GREEN}🔄 Enabling unattended upgrades...${RESET}"
systemctl enable unattended-upgrades
systemctl restart unattended-upgrades

# ─────────────────────────────
# ROOTKIT CHECKERS
# ─────────────────────────────
echo -e "${GREEN}🧬 Configuring RKHunter & Chkrootkit...${RESET}"
sed -i 's|^WEB_CMD.*|WEB_CMD=""|' /etc/rkhunter.conf
sed -i 's|^UPDATE_MIRRORS.*|UPDATE_MIRRORS=0|' /etc/rkhunter.conf
sed -i 's|^MIRRORS_MODE.*|MIRRORS_MODE=0|' /etc/rkhunter.conf
rkhunter --propupd >/dev/null 2>&1 || true

systemctl enable chkrootkit.timer
systemctl start chkrootkit.timer

# ─────────────────────────────
# FINAL STATUS
# ─────────────────────────────
echo ""
echo -e "${GREEN}✅ Hardening completed on $(hostname)${RESET}"
echo "───────────────────────────────────────────────"
echo "• Admin user: $ADMIN_USER (SSH key-only, NOPASSWD sudo)"
echo "• Fail2Ban, UFW, Unattended Upgrades enabled"
if [ "$IS_CONTAINER" = false ]; then
  echo "• Auditd active"
else
  echo "• Auditd skipped (container environment)"
fi
if [ "$SKIP_FIREWALL" = true ]; then
  echo "• Firewall skipped (by flag)"
fi
echo "• SSH hardened (no root login, no password)"
echo "• Rootkit scanners configured (local-only mode)"
echo "───────────────────────────────────────────────"
echo -e "${YELLOW}🔑 Test login: ssh -i ~/.ssh/homelab_ed25519 $ADMIN_USER@$(hostname -I | awk '{print $1}')${RESET}"
