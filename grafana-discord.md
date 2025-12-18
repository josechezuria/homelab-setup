**Last updated:** 2025-11-12

**Applies to:** Grafana v9+ Unified Alerting

---

## 🧭 Overview

This configuration sends **Grafana alert notifications** (CPU, Memory, Disk usage) to a **Discord channel** using a simple webhook integration.

Notifications are triggered from Grafana alert rules and formatted for readability in Discord dark mode.

---

## ⚙️ Method

**Type:** Webhook

**Protocol:** HTTPS (POST)

**Destination:** Discord channel webhook URL

---

## 🧩 Setup Steps

### 1️⃣ Create a Discord Webhook

1. In Discord → go to the desired text channel → **Edit Channel** → **Integrations** → **Webhooks**
2. Click **New Webhook**
3. Name it `Grafana Alerts`
4. Copy the **Webhook URL**

   ```
   https://discord.com/api/webhooks/<token>

   ```

---

### 2️⃣ Add Contact Point in Grafana

1. Go to **Alerting → Contact points → New contact point**
2. Name: `Discord`
3. **Type:** Webhook
4. **URL:**

   ```
   https://discord.com/api/webhooks/<token>

   ```

5. **HTTP Method:** POST
6. **Content Type:** `application/json`
7. **Custom Body:**

   ```json
   {
     "content": "**🚨 Grafana Alert:** {{ .CommonLabels.alertname }}\n> **Instance:** {{ .CommonLabels.instance }}\n> **Status:** {{ .Status | toUpper }}\n> **Summary:** {{ .CommonAnnotations.summary }}"
   }
   ```

8. Save ✅

---

### 3️⃣ Notification Policy

1. Go to **Alerting → Notification policies**
2. Add new policy or edit the default one:
   - **Default contact point:** `Discord`
   - **Group by:** `alertname`
   - **Group wait:** `30s`
   - **Group interval:** `2m`
   - **Repeat interval:** `1h`
3. Save ✅

---

### 4️⃣ Attach Alerts

Each alert rule (CPU, Memory, Disk) will now automatically use the `Discord` contact point.

---

## 📊 Active Alert Rules

| Alert Name       | Query                                                                              | Condition                                             | Duration           | Description                  |
| ---------------- | ---------------------------------------------------------------------------------- | ----------------------------------------------------- | ------------------ | ---------------------------- |
| **CPU Usage**    | `100 - (avg by (instance) (irate(node_cpu_seconds_total{mode="idle"}[5m])) * 100)` | IS ABOVE 85                                           | 5m                 | Detects high CPU load        |
| **Memory Usage** | `(node_memory_MemAvailable_bytes / node_memory_MemTotal_bytes) * 100`              | IS BELOW 15                                           | 5m                 | Detects low available memory |
| **Disk Usage**   | `(node_filesystem_avail_bytes{fstype!~"tmpfs                                       | overlay"} / node_filesystem_size_bytes{fstype!~"tmpfs | overlay"}) \* 100` | IS BELOW 15                  |

---

## 💬 Example Discord Message

**Message Preview:**

```
🚨 Grafana Alert: CPU Usage
> Instance: atlas-node-exporter:9100
> Status: FIRING
> Summary: CPU usage above 85% for 5 minutes

```

**Visual (Discord Dark Mode):**

- Bold header for alert name
- Quote formatting for details
- Clear status (OK / FIRING / Normal)

---

## 🧠 Troubleshooting

| Issue                      | Cause             | Fix                                                            |
| -------------------------- | ----------------- | -------------------------------------------------------------- |
| **No messages in Discord** | Wrong webhook URL | Recreate or test via “Send test notification”                  |
| **400 Bad Request**        | Wrong JSON syntax | Ensure valid JSON body and `application/json` header           |
| **Alert doesn’t trigger**  | Condition not met | Lower threshold temporarily for testing                        |
| **Duplicate alerts**       | Multiple policies | Keep only one default policy using the `Discord` contact point |

---

## 🪣 Optional Improvements

- Add emojis by alert type (🧠 CPU / 💾 Memory / 📀 Disk)
- Create channel-specific webhooks for each host or severity
- Integrate Uptime Kuma webhook later under the same Discord category
