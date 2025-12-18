UPS Host

```bash
nano setup-ups-atlas.sh
# paste the full script above
chmod +x setup-ups-atlas.sh
./setup-ups-atlas.sh

```

Script Host / Atlas

```bash
#!/usr/bin/env bash
# ============================================================
# Network UPS Tools (NUT) setup for Atlas (Primary UPS Host)
# Includes automatic USB permission fix for APC UPS devices
# ============================================================

set -euo pipefail
IFS=$'\n\t'

echo "=== Network UPS Tools Setup for Atlas (Primary Host) ==="

# ------------------------------------------------------------
# 1. USER VARIABLES — EDIT THESE BEFORE RUNNING
# ------------------------------------------------------------
ATLAS_IP="my-ip"           # Your Atlas LAN or Tailscale IP
ADMIN_PASS="myAdminPass123"       # Strong admin password for NUT
CLIENT_PASS="myClientPass123"     # Strong client password for Phoenix/Helios

# ------------------------------------------------------------
# 2. Install NUT packages
# ------------------------------------------------------------
echo "[+] Installing NUT packages..."
apt update -y
apt install -y nut nut-server nut-client

# ------------------------------------------------------------
# 3. Backup old configs
# ------------------------------------------------------------
BACKUP_DIR="/root/nut-backups/nut-$(date +%F-%H%M)"
echo "[+] Backing up existing configs to $BACKUP_DIR"
mkdir -p "$BACKUP_DIR"
cp -a /etc/nut "$BACKUP_DIR" 2>/dev/null || true

# ------------------------------------------------------------
# 4. Configure /etc/nut/ups.conf
# ------------------------------------------------------------
echo "[+] Writing /etc/nut/ups.conf"
cat >/etc/nut/ups.conf <<'EOF'
[myups]
    driver = usbhid-ups
    port = auto
    desc = "Atlas UPS (APC USB)"
EOF

# ------------------------------------------------------------
# 5. Configure /etc/nut/nut.conf
# ------------------------------------------------------------
echo "[+] Writing /etc/nut/nut.conf"
echo "MODE=netserver" >/etc/nut/nut.conf

# ------------------------------------------------------------
# 6. Configure /etc/nut/upsd.conf
# ------------------------------------------------------------
echo "[+] Writing /etc/nut/upsd.conf"
cat >/etc/nut/upsd.conf <<EOF
LISTEN 127.0.0.1 3493
LISTEN ${ATLAS_IP} 3493
EOF

# ------------------------------------------------------------
# 7. Configure /etc/nut/upsd.users
# ------------------------------------------------------------
echo "[+] Writing /etc/nut/upsd.users"
cat >/etc/nut/upsd.users <<EOF
[admin]
  password = ${ADMIN_PASS}
  actions = SET
  instcmds = ALL

[client]
  password = ${CLIENT_PASS}
  upsmon = slave
EOF

# ------------------------------------------------------------
# 8. Configure /etc/nut/upsmon.conf
# ------------------------------------------------------------
echo "[+] Writing /etc/nut/upsmon.conf"
cat >/etc/nut/upsmon.conf <<EOF
MONITOR myups@localhost 1 admin ${ADMIN_PASS} master
MINSUPPLIES 1
SHUTDOWNCMD "/sbin/shutdown -h now"
FINALDELAY 30
NOTIFYFLAG ONBATT  SYSLOG+WALL
NOTIFYFLAG LOWBATT SYSLOG+WALL+EXEC
NOTIFYFLAG ONLINE  SYSLOG+WALL
EOF

# ------------------------------------------------------------
# 9. Optional delay timer (upssched)
# ------------------------------------------------------------
echo "[+] Writing optional /etc/nut/upssched.conf"
cat >/etc/nut/upssched.conf <<'EOF'
PIPEFN /var/run/nut/upssched.pipe
PIPEHANDLER /usr/bin/upssched-cmd
AT ONBATT  * START-TIMER shutdownnow 120
AT ONLINE  * CANCEL-TIMER shutdownnow
AT LOWBATT * EXECUTE shutdownnow
EOF

cat >/usr/bin/upssched-cmd <<'EOF'
#!/usr/bin/env bash
case "$1" in
  shutdownnow)
    /sbin/upsmon -c fsd
    ;;
esac
EOF
chmod +x /usr/bin/upssched-cmd

# ------------------------------------------------------------
# 10. USB Permission Fix (auto applied)
# ------------------------------------------------------------
echo "[+] Applying USB permission fix for APC UPS..."
cat >/etc/udev/rules.d/52-nut-usbups.rules <<'EOF'
# Allow NUT (Network UPS Tools) to access APC UPS devices via USB
SUBSYSTEM=="usb", ATTR{idVendor}=="051d", MODE="0660", GROUP="nut"
EOF

# Reload udev so permissions apply immediately
udevadm control --reload-rules
udevadm trigger

# ------------------------------------------------------------
# 11. Enable and start NUT services
# ------------------------------------------------------------
echo "[+] Enabling and starting NUT services..."
systemctl enable nut-server nut-monitor
systemctl restart nut-server nut-monitor
upsdrvctl stop || true
upsdrvctl start || true

# ------------------------------------------------------------
# 12. Verify UPS detection
# ------------------------------------------------------------
echo "[+] Checking UPS status..."
if upsc myups@localhost >/dev/null 2>&1; then
  echo "✅ UPS detected successfully!"
  upsc myups@localhost | egrep 'model|status|battery|runtime|load'
else
  echo "⚠️ UPS not detected. Attempting scan..."
  nut-scanner -U || true
  echo "If still not found, try replugging the USB cable and rerunning this script."
fi

echo "=== NUT setup complete. Atlas is now the Primary UPS Host ==="

```

Clients / Phoenix, Helios

```bash
nano setup-ups-client.sh
chmod +x setup-ups-client.sh
./setup-ups-client.sh

```

Script Clients / Phoenix, Helios

```bash
#!/usr/bin/env bash
# ============================================================
# Network UPS Tools (NUT) setup for Phoenix / Helios (Client)
# Connects to Atlas UPS host and performs safe shutdown on signal
# ============================================================

set -euo pipefail
IFS=$'\n\t'

echo "=== Network UPS Tools Setup for UPS Client (Phoenix/Helios) ==="

# ------------------------------------------------------------
# 1. USER VARIABLES — 👇 EDIT THESE BEFORE RUNNING
# ------------------------------------------------------------
ATLAS_IP="192.168.0.59"           # Atlas IP (LAN or Tailscale)
CLIENT_PASS="myClientPass123"     # Must match client password set on Atlas
UPS_NAME="myups"                  # Must match UPS name on Atlas (default: myups)

# ------------------------------------------------------------
# 2. Install NUT client package
# ------------------------------------------------------------
echo "[+] Installing NUT client..."
apt update -y
apt install -y nut-client

# ------------------------------------------------------------
# 3. Backup old configs
# ------------------------------------------------------------
BACKUP_DIR="/root/nut-client-backups/nut-$(date +%F-%H%M)"
echo "[+] Backing up existing configs to $BACKUP_DIR"
mkdir -p "$BACKUP_DIR"
cp -a /etc/nut "$BACKUP_DIR" 2>/dev/null || true

# ------------------------------------------------------------
# 4. Configure /etc/nut/nut.conf
# ------------------------------------------------------------
echo "[+] Writing /etc/nut/nut.conf"
echo "MODE=netclient" >/etc/nut/nut.conf

# ------------------------------------------------------------
# 5. Configure /etc/nut/upsmon.conf
# ------------------------------------------------------------
echo "[+] Writing /etc/nut/upsmon.conf"
cat >/etc/nut/upsmon.conf <<EOF
MONITOR ${UPS_NAME}@${ATLAS_IP} 1 client ${CLIENT_PASS} slave
MINSUPPLIES 1
SHUTDOWNCMD "/sbin/shutdown -h now"
FINALDELAY 5
NOTIFYFLAG ONBATT  SYSLOG+WALL
NOTIFYFLAG LOWBATT SYSLOG+WALL
NOTIFYFLAG ONLINE  SYSLOG+WALL
EOF

# ------------------------------------------------------------
# 6. Enable and start NUT monitoring service
# ------------------------------------------------------------
echo "[+] Enabling and starting NUT monitor..."
systemctl enable nut-monitor
systemctl restart nut-monitor

# ------------------------------------------------------------
# 7. Verify UPS communication
# ------------------------------------------------------------
echo "[+] Verifying UPS connectivity to Atlas..."
if upsc ${UPS_NAME}@${ATLAS_IP} >/dev/null 2>&1; then
  echo "✅ Connected successfully to UPS server at ${ATLAS_IP}!"
  upsc ${UPS_NAME}@${ATLAS_IP} | egrep 'model|status|battery|runtime|load'
else
  echo "⚠️ Unable to connect to Atlas (${ATLAS_IP})."
  echo "Check that TCP port 3493 is open and passwords match."
fi

echo "=== NUT setup complete. This node will now safely shut down when Atlas signals a power loss. ==="

```

if not responding open host’s firewall port where’s is runnning
