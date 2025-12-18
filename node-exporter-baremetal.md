## ⚙️ **install-node-exporter.sh (with update support)**

```bash
#!/bin/bash
# ==================================================
# Node Exporter Installer / Updater (no Docker)
# ==================================================

set -e
GREEN="\e[32m"
YELLOW="\e[33m"
NC="\e[0m"

NODE_EXPORTER_USER="node_exporter"
INSTALL_DIR="/usr/local/bin"
SERVICE_FILE="/etc/systemd/system/node_exporter.service"

# --------------------------------------------------
# Detect --update flag
# --------------------------------------------------
MODE="install"
if [[ "$1" == "--update" ]]; then
  MODE="update"
fi

# --------------------------------------------------
# Ensure root
# --------------------------------------------------
if [ "$EUID" -ne 0 ]; then
  echo -e "${YELLOW}Please run as root (sudo).${NC}"
  exit 1
fi

# --------------------------------------------------
# Function: Get latest Node Exporter version
# --------------------------------------------------
get_latest_version() {
  curl -s https://api.github.com/repos/prometheus/node_exporter/releases/latest \
  | grep tag_name | cut -d '"' -f 4 | sed 's/v//'
}

# --------------------------------------------------
# Function: Install or update Node Exporter
# --------------------------------------------------
install_node_exporter() {
  VERSION=$1
  echo -e "${GREEN}📦 Installing Node Exporter v${VERSION}...${NC}"

  cd /tmp
  curl -sLO "https://github.com/prometheus/node_exporter/releases/download/v${VERSION}/node_exporter-${VERSION}.linux-amd64.tar.gz"
  tar xzf node_exporter-${VERSION}.linux-amd64.tar.gz

  # Stop service if running (prevents "Text file busy")
  systemctl stop node_exporter 2>/dev/null || true

  cp node_exporter-${VERSION}.linux-amd64/node_exporter $INSTALL_DIR/
  chown $NODE_EXPORTER_USER:$NODE_EXPORTER_USER $INSTALL_DIR/node_exporter
  chmod 755 $INSTALL_DIR/node_exporter

  rm -rf node_exporter-${VERSION}.linux-amd64*
}

# --------------------------------------------------
# INSTALL MODE
# --------------------------------------------------
if [[ "$MODE" == "install" ]]; then
  echo -e "${GREEN}🚀 Starting Node Exporter installation...${NC}"

  # Create system user
  if ! id -u $NODE_EXPORTER_USER >/dev/null 2>&1; then
    useradd --no-create-home --shell /bin/false $NODE_EXPORTER_USER
    echo -e "${GREEN}Created system user '$NODE_EXPORTER_USER'.${NC}"
  fi

  # Get latest version
  NODE_EXPORTER_VERSION=$(get_latest_version)
  install_node_exporter "$NODE_EXPORTER_VERSION"

  # Create systemd service
  echo -e "${GREEN}Creating systemd service...${NC}"
  cat > $SERVICE_FILE <<EOF
[Unit]
Description=Prometheus Node Exporter
Wants=network-online.target
After=network-online.target

[Service]
User=$NODE_EXPORTER_USER
Group=$NODE_EXPORTER_USER
Type=simple
ExecStart=$INSTALL_DIR/node_exporter \\
  --collector.logind \\
  --collector.processes \\
  --collector.systemd \\
  --web.listen-address=:9100

[Install]
WantedBy=multi-user.target
EOF

  systemctl daemon-reload
  systemctl enable node_exporter --now

  echo -e "${GREEN}✅ Node Exporter v${NODE_EXPORTER_VERSION} installed and running!${NC}"
  echo -e "Metrics available at: http://$(hostname -I | awk '{print $1}'):9100/metrics"

# --------------------------------------------------
# UPDATE MODE
# --------------------------------------------------
elif [[ "$MODE" == "update" ]]; then
  echo -e "${GREEN}🔄 Checking for updates...${NC}"

  if [[ -x "$INSTALL_DIR/node_exporter" ]]; then
    CURRENT_VERSION=$($INSTALL_DIR/node_exporter --version 2>/dev/null | head -n1 | awk '{print $3}')
  else
    CURRENT_VERSION="none"
  fi

  LATEST_VERSION=$(get_latest_version)

  if [[ "$CURRENT_VERSION" == "$LATEST_VERSION" ]]; then
    echo -e "${YELLOW}✅ Node Exporter is already up to date (v${CURRENT_VERSION}).${NC}"
    exit 0
  fi

  echo -e "${GREEN}Updating Node Exporter from v${CURRENT_VERSION} → v${LATEST_VERSION}...${NC}"
  install_node_exporter "$LATEST_VERSION"
  systemctl daemon-reload
  systemctl restart node_exporter

  echo -e "${GREEN}✅ Update complete! Now running v${LATEST_VERSION}.${NC}"
  echo -e "Metrics: http://$(hostname -I | awk '{print $1}'):9100/metrics"
fi

```

---

## 💾 **Usage**

### 🧱 **Fresh Install**

```bash
sudo bash install-node-exporter.sh

```

### 🔄 **Update Later**

```bash
sudo bash install-node-exporter.sh --update

```

---

## 🧠 **How It Work**

- **Detects latest release** from GitHub API.
- If `-update` flag is used:
  - Checks your current version.
  - Downloads only if a newer one exists.
  - Replaces the binary and restarts the service cleanly.
- Keeps your systemd service intact — your Prometheus scrape target stays the same.
