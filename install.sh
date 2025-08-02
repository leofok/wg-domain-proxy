#!/bin/bash

SERVICE_NAME="wg-domain-proxy"
SERVICE_FILE="${SERVICE_NAME}.service"
SCRIPT_NAME="run.sh"
CONFIG_NAME="config.conf"
DEST_SCRIPT_DIR="/opt/${SERVICE_NAME}"
DEST_CONFIG_DIR="/etc/${SERVICE_NAME}"
DEST_SYSTEMD_DIR="/etc/systemd/system"

# Check for root privileges
if [ "$EUID" -ne 0 ]; then
  echo "Error: This script must be run as root. Please use sudo."
  exit 1
fi

echo "--- WG Domain Proxy Installer ---"

# Check for dependencies
for cmd in wg dig ip; do
    if ! command -v $cmd &> /dev/null; then
        echo "Error: Command '${cmd}' not found. Please install the required packages (e.g., wireguard-tools, bind9-dnsutils, iproute2)."
        exit 1
    fi
done

# Check if config file exists
if [ ! -f ./${CONFIG_NAME} ]; then
    echo "Error: Configuration file '${CONFIG_NAME}' not found."
    echo "Please copy 'config.conf.example' to '${CONFIG_NAME}' and edit it first."
    exit 1
fi

echo "Step 1: Creating directories..."
mkdir -p "${DEST_SCRIPT_DIR}"
mkdir -p "${DEST_CONFIG_DIR}"

echo "Step 2: Copying files..."
cp ./${SCRIPT_NAME} "${DEST_SCRIPT_DIR}/"
chmod +x "${DEST_SCRIPT_DIR}/${SCRIPT_NAME}"
cp ./${CONFIG_NAME} "${DEST_CONFIG_DIR}/"
cp ./${SERVICE_FILE} "${DEST_SYSTEMD_DIR}/"

echo "Step 3: Setting up systemd service..."
systemctl daemon-reload
systemctl enable ${SERVICE_NAME}

echo "Step 4: Starting the service..."
systemctl restart ${SERVICE_NAME}

echo "--- Installation Complete ---"
echo "Service '${SERVICE_NAME}' is now running."
echo "To check status: sudo systemctl status ${SERVICE_NAME}"
echo "To view logs: sudo journalctl -fu ${SERVICE_NAME}"
