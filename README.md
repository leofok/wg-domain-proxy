# WG Domain Proxy - Standalone Linux Service

An intelligent WireGuard proxy that automatically routes traffic for specific domains through a VPN. This is ideal for bypassing geo-restrictions for specific services (like cloud APIs) without forcing all system traffic through the VPN.

This project is a standalone version of the original Home Assistant Add-on, designed to run on any modern Linux system.

## Features

* **Domain-Based Split Tunneling**: Only routes traffic for the domains you specify.
* **Dynamic IP Updates**: Periodically checks for DNS changes and automatically updates routing rules and WireGuard peer configuration without downtime.
* **Smart TTL-Based Updates**: Can automatically adjust its IP check frequency based on the lowest DNS TTL of your domains for maximum efficiency.
* **Robust & Self-Contained**: The core logic is a single script with common Linux dependencies.
* **Flexible Deployment**: Can be installed as a standard `systemd` service or run as a Docker container using Docker Compose or a manual command.

## Prerequisites

Ensure the following tools are installed on your Linux host system:
* `git` (to clone the repository)
* `wireguard-tools` (for `wg` and `wg-quick`)
* `bind-tools` or `dnsutils` (for the `dig` command)
* `iproute2` (for the `ip` command)
* `docker` and `docker-compose-plugin` (or `docker-compose`) if using a Docker-based installation.

You can typically install them on a Debian/Ubuntu system with:
```bash
sudo apt-get update
sudo apt-get install git wireguard-tools bind9-dnsutils iproute2 docker.io docker-compose-plugin
```

## Installation

Choose one of the three methods below that best suits your workflow.

---

### Method 1: Standard Installation (systemd service)

This method uses the provided scripts to install the proxy as a native `systemd` service on your host.

1.  **Clone the Repository:**
    ```bash
    git clone https://github.com/leofok/wg-domain-proxy.git
    cd wg-domain-proxy
    ```

2.  **Configure the Service:**
    Copy the example configuration file.
    ```bash
    cp config.conf.example config.conf
    ```
    Now, edit `config.conf` with your favorite text editor (e.g., `nano config.conf`) and fill in your WireGuard client and peer details.

3.  **Run the Installer:**
    The installer script will copy files to their appropriate locations (`/opt` and `/etc`) and set up the `systemd` service.
    ```bash
    sudo bash ./install.sh
    ```
The service will be enabled to start on boot and launched immediately.

---

### Method 2: Docker Compose Installation (Recommended)

This is the easiest and most manageable way to run the service with Docker.

1.  **Clone the Repository:**
    ```bash
    git clone https://github.com/leofok/wg-domain-proxy.git
    cd wg-domain-proxy
    ```

2.  **Prepare the Configuration:**
    Create your configuration file from the example. This file will be used by `docker-compose.yml`.
    ```bash
    cp config.conf.example config.conf
    ```
    Now, edit `config.conf` with a text editor (e.g., `nano config.conf`) and fill in your WireGuard details.

3.  **Run with Docker Compose:**
    This single command will build the Docker image and start the service in the background.
    ```bash
    docker compose up -d
    ```

---

### Method 3: Manual Docker Installation

This method is for users who prefer not to use Docker Compose or need to integrate with existing scripts.

1.  **Clone the Repository:**
    ```bash
    git clone https://github.com/leofok/wg-domain-proxy.git
    cd wg-domain-proxy
    ```

2.  **Prepare the Configuration:**
    It's good practice to place the config in a dedicated directory outside the repo folder.
    ```bash
    mkdir -p /etc/wg-proxy-config
    cp config.conf.example /etc/wg-proxy-config/config.conf
    ```
    Edit `/etc/wg-proxy-config/config.conf` with your details.

3.  **Build the Docker Image:**
    From inside the cloned repository directory, run the build command:
    ```bash
    docker build -t wg-domain-proxy:latest .
    ```

4.  **Run the Container:**
    Execute the following `docker run` command. It uses host networking and grants the necessary capabilities to manage network routes.
    ```bash
    docker run -d \
      --name wg-domain-proxy \
      --restart=always \
      --network=host \
      --cap-add=NET_ADMIN \
      -v /etc/wg-proxy-config/config.conf:/config/config.conf:ro \
      wg-domain-proxy:latest
    ```

## Configuration

All settings are managed in the `config.conf` file. You must fill in the required values.

```bash
#
# WG Domain Proxy Configuration
# Copy this file to config.conf and fill in your details.
#

# --- [Interface] Client Settings ---
# (Required) Your client's WireGuard private key.
CLIENT_PRIVATE_KEY=""

# (Required) The internal VPN IP address for your client (e.g., "10.100.100.2/24").
CLIENT_ADDRESS=""

# (Optional) A public DNS server (e.g., "1.1.1.1") to prevent DNS leaks.
# If left empty, the system's default DNS will be used for resolution, but it won't be routed through the tunnel.
DNS_SERVER=""


# --- [Peer] Server Settings ---
# (Required) Your WireGuard server's public key.
PEER_PUBLIC_KEY=""

# (Required) Your server's public connection endpoint (e.g., "my.server.com:51820").
PEER_ENDPOINT=""

# (Optional) The server's internal VPN IP (e.g., "10.100.100.1/32"). Recommended for stability.
PEER_INTERNAL_ADDRESS=""

# (Optional) A list of any additional static IP addresses or CIDR ranges to route through the VPN.
# Syntax: PEER_ALLOWED_IPS=("ip1/cidr" "ip2/cidr")
PEER_ALLOWED_IPS=()

# (Optional) Defaults to 25.
PERSISTENT_KEEPALIVE="25"


# --- Service Feature Settings ---
# (Required) The list of domains for which traffic should be routed through the VPN.
# Syntax: DOMAINS=("domain1.com" "domain2.com")
DOMAINS=("generativelanguage.googleapis.com" "api.openai.com")

# Choose how often to check for IP updates: 'auto' or 'fixed'.
# 'auto': Uses the lowest DNS TTL of your domains.
# 'fixed': Uses the fixed interval defined below.
UPDATE_STRATEGY="auto"

# Only used if update_strategy is 'fixed'. The frequency in seconds. Defaults to 300.
UPDATE_INTERVAL="300"
```

## Usage and Management

How you manage the service depends on how you installed it.

#### For systemd Installation:
* **Check service status:** `sudo systemctl status wg-domain-proxy`
* **View live logs:** `sudo journalctl -fu wg-domain-proxy`
* **Start/Stop the service:** `sudo systemctl start|stop wg-domain-proxy`
* **Restart the service:** `sudo systemctl restart wg-domain-proxy`

#### For Docker Compose Installation:
* **Check service status:** `docker compose ps`
* **View live logs:** `docker compose logs -f`
* **Stop and remove containers:** `docker compose down`
* **Restart the service:** `docker compose restart`

#### For Manual Docker Installation:
* **Check container status:** `docker ps --filter name=wg-domain-proxy`
* **View live logs:** `docker logs -f wg-domain-proxy`
* **Start/Stop the container:** `docker start|stop wg-domain-proxy`
* **Restart the container:** `docker restart wg-domain-proxy`

## Uninstall

#### For systemd Installation:
If you used the standard installation method, you can easily remove the service and all its components.

1.  Navigate to the cloned repository directory.
2.  Run the uninstaller script with sudo:
    ```bash
    sudo bash ./uninstall.sh
    ```
This will stop the service, remove all installed files, and clean up `systemd`.

#### For Docker Installations:
* **If you used Docker Compose:** Navigate to the directory with your `docker-compose.yml` file and run `docker compose down`. You can then delete the project directory.
* **If you used the manual `docker run` command:** Stop and remove the container with `docker stop wg-domain-proxy && docker rm wg-domain-proxy`. You can then delete the project and configuration directories.
```
