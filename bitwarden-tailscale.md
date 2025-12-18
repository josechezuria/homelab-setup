### ⚙️ Overview

The goal was to deploy Vaultwarden securely, limiting access to devices connected through **Tailscale**, while also testing wildcard proxying with Nginx Proxy Manager for potential future use with other private services.

---

### 🏗️ Setup Steps

1. **Install Tailscale**

   Installed and authenticated Tailscale on the VM `atlas-private`.

   This allows the VM to be part of the private Tailnet and accessible only to authorized nodes.

2. **Deploy Nginx Proxy Manager (NPM)**

   Installed NPM to handle all wildcard subdomains under

   - `.tail.domain.com`.

   Although slightly over-engineered for a single service, it provides flexibility for future private services.

3. **Configure Cloudflare DNS**
   - Added an **A record** pointing to the **Tailscale IP** of `atlas-private`.
   - Used a wildcard:
     ```
     *.tail.josechezuria.com → <tailscale-ip>

     ```
4. **Deploy Vaultwarden (Docker Compose)**

   ```yaml
   services:
     vaultwarden:
       image: vaultwarden/server:latest
       container_name: vaultwarden
       networks:
         - homelab
       environment:
         - DOMAIN=https://vault.tail.domain.com
         - SIGNUPS_ALLOWED=false
       volumes:
         - /srv/vaultwarden:/data

   networks:
     homelab:
       external: true
   ```

   - Vaultwarden runs on the same **`homelab` Docker network** as NPM,
     allowing internal communication via port 80 without exposing it to the LAN or internet.

5. **Configure Reverse Proxy (NPM)**

   In Nginx Proxy Manager:

   - **Domain:** `vault.tail.domain.com`
   - **Forward Hostname / IP:** `vaultwarden`
   - **Forward Port:** `80`

   ✅ Result: `vault.tail.domain.com` is reachable **only through Tailscale**, fully enclosed within a private environment.

---

### 🧩 Notes

- Overhead from NPM is intentional for future scalability.
- Tailscale ensures encryption and private access without needing port forwarding or public exposure.
- Signups are disabled for security—only the admin account can create users.

### ⚠️ Potential Issue to Monitor

- During setup, a **7-day ephemeral Tailscale authentication key** was used.
  If not converted to a reusable or persistent key, **the node may disconnect after 7 days**, breaking access to Vaultwarden and any dependent services.
  **Action:** Before expiration, log in to your Tailscale admin panel and:
  - Confirm whether the key expires soon.
  - Re-authenticate or generate a reusable auth key for persistent access.

---

### 🧩 Notes

- NPM adds a bit of complexity but future-proofs the setup for additional private apps.
- Tailscale ensures encrypted, peer-to-peer communication without any need for port forwarding.
- Vaultwarden signups are disabled for security; only admin can create new users.
- Data is stored locally under `/srv/vaultwarden` for easy backups and persistence.
