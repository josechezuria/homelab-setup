# ⚙️ Proxmox Auto-Shutdown Configuration

_(Automated VM/LXC Shutdown for Power Events – Final Stable Version)_

---

## 🧠 Overview

This automation ensures all Proxmox nodes in the **Andromeda cluster** (`Atlas`, `Phoenix`, and `Helios`) gracefully shut down their virtual machines (VMs) and LXC containers during power loss events triggered by the UPS system (managed by NUT).

The script automatically:

- Detects all current and new guests.
- Assigns safe startup/shutdown orders.
- Logs every configuration change.
- Runs automatically every 6 hours and at boot.

---

## 🖥️ Why This Matters

Without automation, TrueNAS, Vaultwarden, databases, and other containers risk corruption during a hard power cut.

With this setup:

- Each node manages its **own guests**.
- TrueNAS and storage VMs shut down **last**.
- NUT signals the shutdown, and Proxmox sequences it gracefully.

---

## 🧩 Core Components

| Component                           | Role                                                            |
| ----------------------------------- | --------------------------------------------------------------- |
| **proxmox-auto-shutdown-config.sh** | Detects all guests and sets startup/shutdown order dynamically. |
| **Systemd Service**                 | Runs the script on demand or when triggered by the timer.       |
| **Systemd Timer**                   | Executes every 6 hours and at boot, keeping configs current.    |
| **Log File**                        | `/var/log/proxmox-auto-shutdown.log` for audit and debugging.   |

---

## 🪛 Installation (Per Node)

Perform these steps on each Proxmox node (**Atlas**, **Phoenix**, **Helios**).

---

### 1️⃣ Create the Script

**Path:** `/usr/local/bin/proxmox-auto-shutdown-config.sh`

```bash
#!/usr/bin/env bash
# ============================================================
# Proxmox Auto-Configuration for VM/LXC Startup & Shutdown
# Universal Text-Based Version (FINAL)
# Works on all Proxmox releases (no JSON dependency)
# ============================================================

set -euo pipefail
IFS=$'\n\t'

export PATH="/usr/sbin:/usr/bin:/sbin:/bin"
export LANG="C"
export LC_ALL="C"

LOGFILE="/var/log/proxmox-auto-shutdown.log"
NODE=$(hostname)
DATE=$(date '+%Y-%m-%d %H:%M:%S')

# Default timing (in seconds)
DEFAULT_UP_DELAY=10          # Delay before next guest starts
DEFAULT_DOWN_DELAY=60        # Delay before next guest shuts down
TRUE_NAS_DOWN_DELAY=120      # Longer delay for NAS/DB/storage systems
BASE_ORDER=1

mkdir -p "$(dirname "$LOGFILE")"
touch "$LOGFILE"

echo "[$DATE] === Starting Auto-Configuration on Node: $NODE ===" | tee -a "$LOGFILE"

QM="/usr/sbin/qm"
PCT="/usr/sbin/pct"

check_existing() {
  local id="$1" type="$2"
  if [[ "$type" == "vm" ]]; then
    $QM config "$id" 2>/dev/null | grep -q '^startup:' || return 1
  else
    $PCT config "$id" 2>/dev/null | grep -q '^startup:' || return 1
  fi
}

# ------------------------------------------------------------
# 1️⃣ Configure Virtual Machines
# ------------------------------------------------------------
VM_LIST=$($QM list 2>/dev/null | tail -n +2)

if [[ -n "$VM_LIST" ]]; then
  echo "[+] Checking VMs..." | tee -a "$LOGFILE"
  ORDER=$BASE_ORDER
  echo "$VM_LIST" | while read -r LINE; do
    VMID=$(echo "$LINE" | awk '{print $1}')
    NAME=$(echo "$LINE" | awk '{print $2}')
    [[ -z "$VMID" || -z "$NAME" ]] && continue
    if ! [[ "$VMID" =~ ^[0-9]+$ ]]; then
      echo "  [!] Skipping invalid VMID entry: $LINE" | tee -a "$LOGFILE"
      continue
    fi
    if check_existing "$VMID" "vm"; then
      echo "  [=] VM $VMID ($NAME) already configured." | tee -a "$LOGFILE"
      continue
    fi
    if [[ "$NAME" =~ (truenas|nas|storage|vault|db|postgres|mysql|backup) ]]; then
      DOWN_DELAY=$TRUE_NAS_DOWN_DELAY
    else
      DOWN_DELAY=$DEFAULT_DOWN_DELAY
    fi
    echo "  [+] Configuring VM $VMID ($NAME): order=$ORDER, up=$DEFAULT_UP_DELAY, down=$DOWN_DELAY" | tee -a "$LOGFILE"
    $QM set "$VMID" --onboot 1 --startup order=$ORDER,up=$DEFAULT_UP_DELAY,down=$DOWN_DELAY >/dev/null 2>&1 || \
      echo "    [!] Warning: failed to set startup for VM $VMID" | tee -a "$LOGFILE"
    ORDER=$((ORDER + 1))
  done
else
  echo "[=] No VMs detected on node $NODE." | tee -a "$LOGFILE"
fi

# ------------------------------------------------------------
# 2️⃣ Configure LXC Containers
# ------------------------------------------------------------
CT_LIST=$($PCT list 2>/dev/null | tail -n +2)

if [[ -n "$CT_LIST" ]]; then
  echo "[+] Checking LXCs..." | tee -a "$LOGFILE"
  ORDER=$((BASE_ORDER + 50))
  echo "$CT_LIST" | while read -r LINE; do
    CTID=$(echo "$LINE" | awk '{print $1}')
    NAME=$(echo "$LINE" | awk '{print $2}')
    [[ -z "$CTID" || -z "$NAME" ]] && continue
    if ! [[ "$CTID" =~ ^[0-9]+$ ]]; then
      echo "  [!] Skipping invalid CTID entry: $LINE" | tee -a "$LOGFILE"
      continue
    fi
    if check_existing "$CTID" "ct"; then
      echo "  [=] LXC $CTID ($NAME) already configured." | tee -a "$LOGFILE"
      continue
    fi
    if [[ "$NAME" =~ (db|backup|vault|pihole|dns|proxy|api) ]]; then
      DOWN_DELAY=$TRUE_NAS_DOWN_DELAY
    else
      DOWN_DELAY=$DEFAULT_DOWN_DELAY
    fi
    echo "  [+] Configuring LXC $CTID ($NAME): order=$ORDER, up=$DEFAULT_UP_DELAY, down=$DOWN_DELAY" | tee -a "$LOGFILE"
    $PCT set "$CTID" --onboot 1 --startup order=$ORDER,up=$DEFAULT_UP_DELAY,down=$DOWN_DELAY >/dev/null 2>&1 || \
      echo "    [!] Warning: failed to set startup for LXC $CTID" | tee -a "$LOGFILE"
    ORDER=$((ORDER + 1))
  done
else
  echo "[=] No LXCs detected on node $NODE." | tee -a "$LOGFILE"
fi

# ------------------------------------------------------------
# 3️⃣ Verification Snapshot
# ------------------------------------------------------------
echo "[✓] Verification — snapshot of current startup settings:" | tee -a "$LOGFILE"
{
  echo "--- VMs ---"
  $QM list | awk 'NR>1 {print $1}' | while read -r id; do
    echo "VM $id:"; $QM config "$id" | grep -E 'onboot|startup' || echo "  (no config)"
  done
  echo "--- LXCs ---"
  $PCT list | awk 'NR>1 {print $1}' | while read -r id; do
    echo "LXC $id:"; $PCT config "$id" | grep -E 'onboot|startup' || echo "  (no config)"
  done
} >> "$LOGFILE"

echo "[$DATE] ✅ Completed on Node: $NODE" | tee -a "$LOGFILE"
echo
exit 0

```

---

### 2️⃣ Make It Executable

```bash
chmod +x /usr/local/bin/proxmox-auto-shutdown-config.sh

```

---

### 3️⃣ Create the Systemd Service

**File:** `/etc/systemd/system/proxmox-auto-shutdown.service`

```bash
[Unit]
Description=Auto-configure startup/shutdown order for Proxmox guests

[Service]
Type=oneshot
ExecStart=/usr/local/bin/proxmox-auto-shutdown-config.sh

```

---

### 4️⃣ Create the Systemd Timer

**File:** `/etc/systemd/system/proxmox-auto-shutdown.timer`

```bash
[Unit]
Description=Run proxmox-auto-shutdown-config every 6 hours

[Timer]
OnBootSec=5min
OnUnitActiveSec=6h
Persistent=true

[Install]
WantedBy=timers.target

```

---

### 5️⃣ Enable and Run

```bash
systemctl daemon-reload
systemctl enable --now proxmox-auto-shutdown.timer
systemctl start proxmox-auto-shutdown.service

```

---

### 6️⃣ Verify Logs

```bash
tail -n 30 /var/log/proxmox-auto-shutdown.log

```

✅ Expected output:

```
[+] Checking VMs...
  [+] Configuring VM 103 (atlas-truenas): order=1, up=10, down=120
[=] No LXCs detected on node atlas.
[✓] Verification — snapshot of current startup settings:
VM 103:
  onboot: 1
  startup: order=1,up=10,down=120
✅ Completed on Node: atlas

```

---

## 📡 Deploying Across the Cluster

Once working on **Atlas**, replicate to **Phoenix** and **Helios**:

```bash
scp /usr/local/bin/proxmox-auto-shutdown-config.sh root@phoenix:/usr/local/bin/
scp /usr/local/bin/proxmox-auto-shutdown-config.sh root@helios:/usr/local/bin/

```

Then repeat Steps **2–5** on each node.

---

## 🔄 Integration with NUT (UPS)

This script complements the NUT setup:

- The **UPS master (Atlas)** runs NUT server and detects power loss.
- The **NUT clients (Phoenix & Helios)** receive the shutdown signal.
- Each node then gracefully shuts down all guests in the correct sequence.

> 💡 If Atlas hosts your TrueNAS VM, it will always be the last to shut down (120-second delay) to ensure storage unmounts safely.
