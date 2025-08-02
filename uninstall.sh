#!/bin/bash

SERVICE_NAME="wg-domain-proxy"
DEST_SCRIPT_DIR="/opt/${SERVICE_NAME}"
DEST_CONFIG_DIR="/etc/${SERVICE_NAME}"
DEST_SYSTEMD_FILE="/etc/systemd/system/${SERVICE_NAME}.service"

# Check for root privileges
if [ "$EUID" -ne 0 ]; then
  echo "Error: This script must be run as root. Please use sudo."
  exit 1
fi

echo "--- WG Domain Proxy Uninstaller ---"

echo "Step 1: Stopping and disabling the service..."
systemctl stop ${SERVICE_NAME}
systemctl disable ${SERVICE_NAME}

# Forcefully stop WireGuard interface managed by the script
if ip link show wg0 > /dev/null 2>&1; then
    echo "Bringing down wg0 interface..."
    wg-quick down /tmp/wg-domain-proxy.conf 2>/dev/null || ip link delete wg0
fi

echo "Step 2: Removing installed files..."
rm -f "${DEST_SYSTEMD_FILE}"
rm -rf "${DEST_SCRIPT_DIR}"
rm -rf "${DEST_CONFIG_DIR}"

echo "Step 3: Reloading systemd daemon..."
systemctl daemon-reload

echo "--- Uninstallation Complete ---"
echo "The WG Domain Proxy service and all its files have been removed."
