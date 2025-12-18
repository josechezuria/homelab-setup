#Automated installer for chkrootkit with Discord webhook notifications. Sends daily security scan results to a Discord channel.#

#create file with
#nano ~/chkrootkit-discord-installer.sh

#!/bin/bash

#####################################################
# Chkrootkit Discord Notifications Installer
#####################################################

##############################################
# PASTE YOUR DISCORD WEBHOOK URL HERE:
##############################################
DISCORD_WEBHOOK="PASTE_YOUR_WEBHOOK_URL_HERE"
##############################################

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

print_success() {
    echo -e "${GREEN}✓ $1${NC}"
}

print_error() {
    echo -e "${RED}✗ $1${NC}"
}

print_info() {
    echo -e "${YELLOW}ℹ $1${NC}"
}

# Check if running as root
if [[ $EUID -ne 0 ]]; then
    print_error "This script must be run as root"
    echo "Please run: sudo bash $0"
    exit 1
fi

# Check if webhook was set
if [[ "$DISCORD_WEBHOOK" == "PASTE_YOUR_WEBHOOK_URL_HERE" ]]; then
    print_error "Please edit the script and add your Discord webhook URL!"
    echo ""
    echo "Open the script with:"
    echo "  nano $0"
    echo ""
    echo "And replace PASTE_YOUR_WEBHOOK_URL_HERE with your webhook URL"
    exit 1
fi

# Start installation
echo -e "${BLUE}"
echo "========================================="
echo "  Chkrootkit Discord Setup"
echo "========================================="
echo -e "${NC}"
echo ""
echo "Hostname: $(hostname)"
echo "Webhook: ${DISCORD_WEBHOOK:0:50}..."
echo ""
print_info "Starting installation..."
sleep 2

# Install packages
echo ""
print_info "Installing packages..."
apt update -qq > /dev/null 2>&1
apt install -y chkrootkit mailutils curl > /dev/null 2>&1
print_success "Packages installed"

# Configure chkrootkit
echo ""
print_info "Configuring chkrootkit..."
mkdir -p /etc/chkrootkit
cat > /etc/chkrootkit/chkrootkit.conf << 'EOF'
RUN_DAILY="true"
DIFF_MODE="true"
RUN_DAILY_OPTS=""
EOF
print_success "Chkrootkit configured"

# Create Discord script
echo ""
print_info "Creating Discord notification script..."
cat > /usr/local/bin/chkrootkit-to-discord.sh << 'SCRIPTEOF'
#!/bin/bash

DISCORD_WEBHOOK="WEBHOOK_PLACEHOLDER"
HOSTNAME=$(hostname)

if ! grep -q "chkrootkit" /var/mail/root 2>/dev/null; then
    exit 0
fi

DATE=$(tail -200 /var/mail/root | grep "^Date:" | tail -1 | cut -d' ' -f2-)
INFECTED=$(tail -500 /var/mail/root | grep "infected" | grep -v "not infected")

if [[ -n "$INFECTED" ]]; then
    CLEAN_MSG=$(echo "$INFECTED" | head -20 | sed 's/"/\\"/g' | sed "s/'/\\'/g")
    curl -H "Content-Type: application/json" -X POST -d "{\"content\": \"🚨 **SECURITY ALERT - $HOSTNAME**\n\`\`\`\n$CLEAN_MSG\n\`\`\`\"}" "$DISCORD_WEBHOOK" > /dev/null 2>&1
else
    curl -H "Content-Type: application/json" -X POST -d "{\"content\": \"✅ **$HOSTNAME** - Chkrootkit scan clean\"}" "$DISCORD_WEBHOOK" > /dev/null 2>&1
fi
SCRIPTEOF

# Replace placeholder with actual webhook
sed -i "s|WEBHOOK_PLACEHOLDER|$DISCORD_WEBHOOK|g" /usr/local/bin/chkrootkit-to-discord.sh

chmod +x /usr/local/bin/chkrootkit-to-discord.sh
print_success "Discord script created"

# Setup cron job
echo ""
print_info "Setting up cron job..."
if crontab -l 2>/dev/null | grep -q "chkrootkit-to-discord.sh"; then
    print_info "Cron job already exists"
else
    (crontab -l 2>/dev/null; echo "0 22 * * * /usr/local/bin/chkrootkit-to-discord.sh") | crontab -
    print_success "Cron job added (runs daily at 22:00 UTC)"
fi

# Run initial scan
echo ""
print_info "Running initial scan..."
/usr/sbin/chkrootkit-daily > /dev/null 2>&1 || true
print_success "Initial scan complete"

# Create baseline
echo ""
print_info "Creating baseline..."
if [[ -f /var/log/chkrootkit/log.today ]]; then
    cp -a /var/log/chkrootkit/log.today /var/log/chkrootkit/log.expected
    print_success "Baseline created"
fi

# Send test notification
echo ""
print_info "Sending test notification to Discord..."
echo "Test from $(hostname)" | mail -s "[chkrootkit] test" root 2>/dev/null
sleep 2
/usr/local/bin/chkrootkit-to-discord.sh

# Done!
echo ""
echo -e "${GREEN}========================================="
echo "  Installation Complete! ✓"
echo "=========================================${NC}"
echo ""
echo "✓ Chkrootkit installed"
echo "✓ Daily scans enabled (~21:54 UTC)"
echo "✓ Discord notifications: 22:00 UTC"
echo "✓ Test notification sent"
echo ""
echo "Check Discord for your test message!"
echo ""

exit 0

#make it executable and install it with
#chmod +x ~/chkrootkit-discord-installer.sh
#sudo ~/chkrootkit-discord-installer.sh