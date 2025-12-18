**Centralized Homelab Alerts (Uptime Kuma + Proxmox + Future Integrations)**

---

## 📘 Overview

This system delivers **real-time homelab notifications** to a Discord channel via secure webhooks.

Currently, **Uptime Kuma** acts as the primary monitoring hub, while **Proxmox** sends critical node and backup alerts.

Future integrations will include **Prometheus + Alertmanager**, **Nextcloud**, and **TrueNAS**.

---

## ⚙️ Architecture

### 🔹 Current (Active Setup)

```
                    ┌─────────────────────────────┐
                    │       Homelab Nodes         │
                    │ (Atlas / Phoenix / etc.)    │
                    └────────────┬────────────────┘
                                 │
                                 │  Ping / HTTP / Docker checks
                                 ▼
                      ┌───────────────────────┐
                      │      Uptime Kuma      │
                      │   (Monitoring LXC)    │
                      └───────────┬───────────┘
                                  │
                                  │  POST → Discord Webhook
                                  ▼
                     ┌────────────────────────────┐
                     │ Discord Channel #alerts     │
                     └────────────────────────────┘

```

### 🔹 Extended Setup (Proxmox)

```
┌──────────────────────────────┐
│          Proxmox             │
│  VM / Node / Backup Events   │
└──────────────┬───────────────┘
               │
               │ POST → Discord Webhook
               ▼
     ┌────────────────────────────┐
     │ Discord Channel #alerts    │
     └────────────────────────────┘

```

### 🔹 Future Plan

```
 [All Sources: Proxmox, Kuma, Prometheus, Docker, TrueNAS]
               │
               ▼
   ┌────────────────────────────────────┐
   │ Unified Notification Handler (Lab) │
   │  • Parses & formats messages       │
   │  • Routes to Discord/Email/Slack   │
   └──────────────────┬─────────────────┘
                      │
          ┌───────────▼───────────┐
          │ Discord #homelab-alerts│
          └────────────────────────┘

```

---

## 🧩 Implementation Details

### Webhook Schema

````bash
Method: POST
URL: https://discord.com/api/webhooks/{{ secrets.token }}
Headers:
  Content-Type: application/json
Body:
{
  "content": "``` {{ escape message }}```"
}

````

### Secret Key Storage in Proxmox

````
┌─────────────────────────────┐
│ Proxmox Webhook Target      │
│─────────────────────────────│
│ Name:        Discord        │
│ Method:      POST           │
│ URL:         https://discord.com/api/webhooks/{{ secrets.token }}
│ Key Field:   token           │
│ Headers:     Content-Type: application/json
│ Body: {
│   "content": "``` {{ escape message }}```"
│ }
│─────────────────────────────│
│ Secrets:                    │
│   token: your_webhook-token
└─────────────────────────────┘

````

> 🔒 {{ secrets.token }} is replaced at runtime; the real Discord token never appears in plain text.

---

## 🧠 Uptime Kuma Integration

- Monitors: Ping, HTTP, TCP, Docker, Nextcloud, Vaultwarden availability.
- Notification type: Discord Webhook.
- Message template: `{{msg}}`

**Sample Alerts**

```
⚠️ Service Down: Atlas Node Exporter
✅ Service Restored: Atlas Node Exporter (38 ms)

```

---

## 🧪 Testing

```bash
curl -H "Content-Type: application/json" \
     -X POST \
     -d '{"content": "✅ Test alert from Atlas"}' \
     https://discord.com/api/webhooks/<id>/<token>

```

Or inside Uptime Kuma:

`Notifications → Discord → Send Test`

---

## ⚠️ Troubleshooting

| Issue               | Likely Cause                   | Resolution                     |
| ------------------- | ------------------------------ | ------------------------------ |
| No Discord message  | Invalid URL or deleted webhook | Recreate and update URL/token. |
| JSON error          | Syntax error in body           | Validate JSON format.          |
| Message unformatted | Missing backticks              | Use ``` blocks.                |
| Timeout             | Firewall blocking HTTPS 443    | Allow `discord.com:443`.       |

---

## 🪲 Known Issues / Unresolved Bugs (As of Nov 2025)

```
[1]  Some Uptime Kuma monitors show:
     "Inaccessible child process"
     or "getaddrinfo ENOTFOUND"

```

**Observed Behavior**

- Random services (especially internal ones) appear as _Inaccessible child_ or fail DNS lookups.
- Checks fail intermittently despite services being up.
- Restarting Uptime Kuma temporarily resolves some instances.

**Possible Root Causes**

| Hypothesis                | Description                                                                                   |
| ------------------------- | --------------------------------------------------------------------------------------------- |
| 🔸 DNS Resolution Failure | Kuma container or LXC may not inherit host DNS (especially with systemd-resolved or Pi-hole). |
| 🔸 Network Isolation      | Bridge or VLAN config blocks Kuma’s LXC from reaching internal IPs.                           |
| 🔸 Child Process Limit    | Node.js spawn limits reached if too many monitors run simultaneously.                         |
| 🔸 Hostname Mismatch      | Monitors using FQDNs not resolvable from internal network.                                    |

**Workarounds in Testing**

```
- Verify Kuma container DNS (cat /etc/resolv.conf)
- Set explicit nameserver 1.1.1.1 or local DNS
- Use IP instead of hostname for internal checks
- Restart Kuma or reduce monitor interval
- Review /var/log/uptime-kuma/ for child spawn errors

```

🧭 These errors are non-critical and do not affect Discord notification delivery,

but they can hide real downtime events. A dedicated debug session is planned.

---

## 🧰 Maintenance & Security

```
✔ Rotate Discord tokens periodically.
✔ Store webhook URLs in Proxmox Secrets or .env.
✔ Restrict Discord channel access.
✔ Validate alerts after service updates.
✔ Document webhooks and tokens privately.

```

---

## 🔮 Future Integrations

| Service                             | Type                 | Status       | Notes                  |
| ----------------------------------- | -------------------- | ------------ | ---------------------- |
| **Uptime Kuma**                     | Uptime / Ping / HTTP | ✅ Active    | Primary alert system   |
| **Proxmox**                         | VM / Node events     | ✅ Active    | Webhook target         |
| **Prometheus + Alertmanager**       | Metrics              | ⚙️ Planned   | Alertmanager → Discord |
| **Docker (Watchtower replacement)** | Updates              | 💤 Replacing | Custom monitor soon    |
| **TrueNAS / Nextcloud**             | Backup / Health      | ⚙️ Planned   | Same endpoint          |
| **Proxmox Backup Server**           | Backup status        | ✅ Working   | Optional alerts        |

---

## 🧭 Future Flow (Target Model)

```
 ┌─────────────────────────────────────────────┐
 │              Homelab Services               │
 │─────────────────────────────────────────────│
 │ Uptime Kuma | Proxmox | Prometheus | Docker │
 └───────────────────────┬─────────────────────┘
                         │
                         ▼
             ┌──────────────────────────┐
             │ Unified Notification Hub │
             │ (Planned Local Service)  │
             └───────────┬──────────────┘
                         │
            ┌────────────▼────────────┐
            │ Discord #homelab-alerts │
            └─────────────────────────┘

```

---
