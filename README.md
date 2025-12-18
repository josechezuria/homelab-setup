# Homelab Setup

Documentation and scripts for my Proxmox-based homelab cluster (Andromeda).

## Overview

This repo contains configuration guides, automation scripts, and documentation for managing a multi-node Proxmox environment with centralized monitoring and alerting.

**Cluster Nodes:** Atlas, Phoenix, Helios

## Documentation

| File                                                     | Description                                                    |
| -------------------------------------------------------- | -------------------------------------------------------------- |
| [discord-webhook.md](discord-webhook.md)                 | Centralized alerts via Discord webhooks (Uptime Kuma, Proxmox) |
| [graceful-shutdown.md](graceful-shutdown.md)             | Auto-shutdown configuration for VMs/LXCs during power events   |
| [grafana-discord.md](grafana-discord.md)                 | Grafana alerting to Discord                                    |
| [node-exporter-baremetal.md](node-exporter-baremetal.md) | Prometheus node exporter setup on bare metal                   |
| [subnet-router.md](subnet-router.md)                     | Subnet routing configuration                                   |
| [ups-config.md](ups-config.md)                           | NUT UPS configuration for graceful shutdowns                   |

## Scripts

Manual scripts that require editing before use (webhook URLs, credentials, etc.).

See [scripts/manual/README.md](scripts/manual/README.md) for usage instructions.

| Script                     | Description                                          |
| -------------------------- | ---------------------------------------------------- |
| `chkrootkit-to-discord.sh` | Installs chkrootkit with daily Discord notifications |
| `security-lxcs_v1.sh`      | Security hardening for LXC containers                |
| `security-vms_v1.sh`       | Security hardening for VMs                           |

## Stack

- **Hypervisor:** Proxmox VE
- **Monitoring:** Uptime Kuma, Prometheus, Grafana
- **Notifications:** Discord webhooks
- **Power Management:** NUT (Network UPS Tools)

## Future Plans

- [ ] Curl-pipeable versions of scripts (one-liner installs)
- [ ] Prometheus + Alertmanager integration
- [ ] TrueNAS and Nextcloud alerting
- [ ] Unified notification hub for all services
- [ ] Ansible playbooks for automated deployment

## License

This project is open source and available for anyone to use, modify, and learn from.

Feel free to fork, adapt to your own homelab, or submit improvements.

MIT License
