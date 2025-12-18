# phoenix-remote

# 🧩 Tailscale Subnet Router Setup Guide (Proxmox LXC Version)

> Purpose: This document describes how to configure an unprivileged Debian LXC container as a Tailscale Subnet Router, giving remote access to your entire LAN and homelab.

---

## 🧠 Overview

This container will:

- Connect to your Tailscale network
- Advertise your LAN subnet (example: `192.168.0.0/24`)
- Route remote traffic from Tailscale → LAN
- Keep your existing DNS resolver (Pi-hole, AdGuard, etc.)

---

## ⚙️ A) On the Proxmox Host

### 1️⃣ Create the container

Example (Debian 12 template):

```bash
pct create 101 local:vztmpl/debian-12-standard_12.0-1_amd64.tar.zst \
  --hostname tailscale-subnet \
  --cores 1 --memory 512 --swap 512 \
  --rootfs local-lvm:8 \
  --net0 name=eth0,bridge=vmbr0,ip=<PUT LAN IP HERE>/24,gw=<PUT LAN GATEWAY HERE>,type=veth,firewall=1 \
  --ostype debian --unprivileged 1 \
  --features nesting=1,keyctl=1

```

Example (if you prefer DHCP and have a reserved address):

```bash
pct create 101 local:vztmpl/debian-12-standard_12.0-1_amd64.tar.zst \
  --hostname tailscale-subnet \
  --cores 1 --memory 512 --swap 512 \
  --rootfs local-lvm:8 \
  --net0 name=eth0,bridge=vmbr0,ip=dhcp,type=veth,firewall=1 \
  --ostype debian --unprivileged 1 \
  --features nesting=1,keyctl=1

```

---

### 2️⃣ Edit LXC permissions (required for Tailscale)

Stop and edit the container:

```bash
pct stop 101
nano /etc/pve/lxc/101.conf

```

Append these lines:

```
# --- Required for Tailscale Subnet Router ---
features: nesting=1,keyctl=1
unprivileged: 1
lxc.apparmor.profile: unconfined
lxc.cap.drop:
lxc.cgroup2.devices.allow: a
lxc.cgroup2.devices.allow: c 10:200 rwm
lxc.mount.entry: /dev/net/tun dev/net/tun none bind,create=file
lxc.mount.auto: proc:rw sys:rw

```

Save and restart:

```bash
pct start 101
pct exec 101 /bin/bash

```

> ⚠️ The warning explicitly configured lxc.apparmor.profile overrides features:nesting is expected — ignore it.

---

## 🐧 B) Inside the Container

You’ll now run a shell script that installs and configures Tailscale.

---

### 1️⃣ Save the script

Create the file:

```bash
nano /root/setup_tailscale_subnet.sh

```

Paste the following:

```bash
#!/usr/bin/env bash
# ==============================================================================
# setup_tailscale_subnet.sh
#
# Purpose:
#   Turns this LXC into a Tailscale Subnet Router.
#
#   Steps:
#     1. Install prerequisites + Tailscale
#     2. Enable IP forwarding
#     3. Start Tailscale and advertise your LAN subnet
#
# Replace placeholders below (e.g. <PUT LAN IP HERE>) when reusing this document.
# ==============================================================================

set -euo pipefail

# --- CONFIGURE YOUR NETWORK HERE ---
FALLBACK_LAN_SUBNET="<PUT YOUR LAN SUBNET HERE>   # e.g., 192.168.0.0/24"
PRIMARY_DNS="<PUT YOUR DNS SERVER IP HERE>        # e.g., 192.168.0.224"
DEFAULT_GW="<PUT YOUR LAN GATEWAY IP HERE>        # e.g., 192.168.0.1"

ACCEPT_ROUTES="true"            # allow routes from other nodes
ADVERTISE_EXIT_NODE="false"     # don't serve as exit node (optional)
# ----------------------------------

echo "[+] Hostname: $(hostname)"
ip -br addr || true
echo

echo "[+] Updating system and installing dependencies..."
apt update -y
DEBIAN_FRONTEND=noninteractive apt upgrade -y
apt install -y curl iproute2 iptables ipcalc

echo "[+] Detecting LAN subnet..."
DETECTED_SUBNET="$(ip route | awk '/proto kernel/ && /eth0/ {print $1; exit}')"
LAN_SUBNET="${DETECTED_SUBNET:-$FALLBACK_LAN_SUBNET}"
echo "[i] Using subnet: ${LAN_SUBNET}"

# --- Install Tailscale ---
if ! command -v tailscale >/dev/null 2>&1; then
  echo "[+] Installing Tailscale..."
  curl -fsSL https://tailscale.com/install.sh | sh
else
  echo "[i] Tailscale already installed."
fi

systemctl enable tailscaled
systemctl restart tailscaled

# --- Enable IP forwarding ---
echo "[+] Enabling IPv4/IPv6 forwarding..."
grep -q '^net.ipv4.ip_forward' /etc/sysctl.conf \
  && sed -i 's/^net.ipv4.ip_forward.*/net.ipv4.ip_forward=1/' /etc/sysctl.conf \
  || echo 'net.ipv4.ip_forward=1' >> /etc/sysctl.conf
grep -q '^net.ipv6.conf.all.forwarding' /etc/sysctl.conf \
  && sed -i 's/^net.ipv6.conf.all.forwarding.*/net.ipv6.conf.all.forwarding=1/' /etc/sysctl.conf \
  || echo 'net.ipv6.conf.all.forwarding=1' >> /etc/sysctl.conf
sysctl -w net.ipv4.ip_forward=1 >/dev/null
sysctl -w net.ipv6.conf.all.forwarding=1 >/dev/null

# --- Wait for tailscaled to be ready ---
echo "[+] Waiting for tailscaled socket..."
for i in {1..20}; do
  if ss -lx | grep -q '/var/run/tailscale/tailscaled.sock'; then
    echo "[+] tailscaled socket ready."
    break
  fi
  sleep 0.5
  [[ $i -eq 20 ]] && { echo "[-] tailscaled not ready. Check logs."; exit 1; }
done

# --- Bring up Tailscale ---
echo
echo "[+] Running tailscale up..."
tailscale up \
  --advertise-routes="${LAN_SUBNET}" \
  --accept-dns=false \
  --accept-routes="${ACCEPT_ROUTES}" \
  --advertise-exit-node="${ADVERTISE_EXIT_NODE}" \
  --reset || true

cat <<EOF

----------------------------------------------------
Tailscale Subnet Router Setup Complete (initial run)

Next steps:
1) Copy the login URL above into your browser and sign in.
2) In the Tailscale Admin Console:
   https://login.tailscale.com/admin/machines
   - Approve this device.
   - Enable subnet routes for: ${LAN_SUBNET}

3) Verify:
   tailscale status
   ip a | grep tailscale

4) Test from another Tailscale device:
   ping <PUT LAN GATEWAY IP HERE>
   ping <PUT LAN DNS SERVER IP HERE>
   ssh <user>@<any LAN host IP>

----------------------------------------------------
EOF

```

---

### 2️⃣ Make it executable and run it

```bash
chmod +x /root/setup_tailscale_subnet.sh
sudo /root/setup_tailscale_subnet.sh

```

You’ll see a login URL — open it and authenticate with your Tailscale account.

---

### 3️⃣ Approve subnet in Tailscale Admin

Visit:

> https://login.tailscale.com/admin/machines

Find your LXC hostname and click **Enable Subnet Routes** for your LAN range (e.g., `192.168.0.0/24`).

---

### 4️⃣ Verify it’s working

Inside the container:

```bash
tailscale status
tailscale ip -4
ip a | grep tailscale

```

You should see something like:

```
6: tailscale0: <POINTOPOINT,MULTICAST,UP,LOWER_UP>
    inet 100.x.x.x/32 scope global tailscale0

```

---

### 5️⃣ Test from any Tailscale-connected device

```bash
tailscale ping <PUT LAN IP HERE>
ping <PUT LAN GATEWAY IP HERE>
ping <PUT LAN DNS SERVER IP HERE>

```

If you get replies, your subnet router works perfectly. ✅

---

### Optional: Template It for Future Use

Once you’ve confirmed it works:

```bash
pct shutdown 101
pct template 101

```

Now you can instantly clone a working Tailscale router whenever needed:

```bash
pct clone 101 150 --hostname new-subnet-router --full 1

```
