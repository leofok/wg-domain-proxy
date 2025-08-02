#!/bin/bash

# --- Helper Functions ---
function log_info() {
    echo "$(date -u --rfc-3339=seconds) [INFO] $1"
}

function log_warn() {
    echo "$(date -u --rfc-3339=seconds) [WARN] $1"
}

function log_error() {
    echo "$(date -u --rfc-3339=seconds) [ERROR] $1" >&2
}

# --- Configuration Loading ---
# Determine config file location for standard and Docker installs
CONFIG_PATHS=("/config/config.conf" "/etc/wg-domain-proxy/config.conf")
CONFIG_FILE=""
for path in "${CONFIG_PATHS[@]}"; do
    if [ -f "$path" ]; then
        CONFIG_FILE="$path"
        break
    fi
done

if [ -z "$CONFIG_FILE" ]; then
    log_error "Configuration file not found in any of the expected paths: ${CONFIG_PATHS[*]}"
    exit 1
fi

log_info "Loading configuration from ${CONFIG_FILE}..."
source "${CONFIG_FILE}"

# --- State and Temp Files ---
WG_CONF_PATH="/tmp/wg-domain-proxy.conf"
MANAGED_IPS_PATH="/tmp/managed_ips.txt"


# --- Core Functions ---
function cleanup() {
    log_info "Stopping WireGuard interface..."
    if ip link show wg0 > /dev/null 2>&1; then
        wg-quick down "${WG_CONF_PATH}"
    fi
    rm -f "${WG_CONF_PATH}" "${MANAGED_IPS_PATH}"
    log_info "Cleanup complete."
}

function resolve_domains() {
    local domains_to_resolve=("$@")
    local resolved_ips=()
    for DOMAIN in "${domains_to_resolve[@]}"; do
        # Query for both A (IPv4) and AAAA (IPv6) records
        IP_LIST=$( (dig +short A "$DOMAIN"; dig +short AAAA "$DOMAIN") )
        for IP in $IP_LIST; do
            if [[ "$IP" =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
                resolved_ips+=("${IP}/32")
            elif [[ "$IP" =~ ^[0-9a-fA-F:]+$ ]]; then
                resolved_ips+=("${IP}/128")
            fi
        done
    done
    printf "%s\n" "${resolved_ips[@]}" | sort -u
}

function get_minimum_ttl() {
    local domains_to_check=("$@")
    local min_ttl=86400 # Default: 1 day

    for DOMAIN in "${domains_to_check[@]}"; do
        TTL_LIST=$(dig "$DOMAIN" | awk '/^[^;]/ && $4 ~ /A|AAAA/ {print $2}')
        for TTL in $TTL_LIST; do
            if [[ "$TTL" =~ ^[0-9]+$ ]] && [ "$TTL" -lt "$min_ttl" ]; then
                min_ttl=$TTL
            fi
        done
    done

    min_ttl=$((min_ttl + 5)) # Add 5s buffer
    if [ "$min_ttl" -lt 60 ]; then
        min_ttl=60 # Hard minimum of 60s
    fi
    echo "$min_ttl"
}


# --- Main Program ---
trap "cleanup" SIGTERM SIGHUP SIGINT
log_info "Starting WG Domain Proxy Service..."

# Ensure a clean slate on every start
log_info "Ensuring any stale wg0 interface is deleted..."
ip link delete wg0 >/dev/null 2>&1 || true


# --- Step 1: Pre-resolve domains ---
log_info "Pre-resolving domains for initial AllowedIPs list..."
INITIAL_RESOLVED_IPS=$(resolve_domains "${DOMAINS[@]}")
echo "${INITIAL_RESOLVED_IPS}" > "${MANAGED_IPS_PATH}"
log_info "Resolved IPs: $(echo ${INITIAL_RESOLVED_IPS} | tr '\n' ' ')"


# --- Step 2: Build the final AllowedIPs list ---
ALL_IPS_ARRAY=()
[ -n "${PEER_INTERNAL_ADDRESS}" ] && ALL_IPS_ARRAY+=("${PEER_INTERNAL_ADDRESS}")
[ ${#PEER_ALLOWED_IPS[@]} -gt 0 ] && ALL_IPS_ARRAY+=("${PEER_ALLOWED_IPS[@]}")
if [ -n "${DNS_SERVER}" ]; then
    log_info "Adding DNS server ${DNS_SERVER} to AllowedIPs to prevent DNS leaks."
    ALL_IPS_ARRAY+=("${DNS_SERVER}/32")
fi
while IFS= read -r line; do
    [ -n "$line" ] && ALL_IPS_ARRAY+=("$line")
done < "${MANAGED_IPS_PATH}"

if [ ${#ALL_IPS_ARRAY[@]} -eq 0 ]; then
    log_warn "AllowedIPs list is empty. This may route all traffic (0.0.0.0/0) depending on server config."
fi

FINAL_ALLOWED_IPS=$(printf "%s\n" "${ALL_IPS_ARRAY[@]}" | sort -u | tr '\n' ',' | sed 's/,$//')
log_info "Final initial AllowedIPs: ${FINAL_ALLOWED_IPS}"


# --- Step 3: Generate config and start WireGuard ---
log_info "Generating WireGuard config at ${WG_CONF_PATH}..."
# Use a temporary interface name to avoid conflicts if wg0 is used elsewhere
INTERFACE_SECTION="[Interface]\nPrivateKey = ${CLIENT_PRIVATE_KEY}\nAddress = ${CLIENT_ADDRESS}"
[ -n "${DNS_SERVER}" ] && INTERFACE_SECTION+="\nDNS = ${DNS_SERVER}"

PEER_SECTION="[Peer]\nPublicKey = ${PEER_PUBLIC_KEY}\nEndpoint = ${PEER_ENDPOINT}\nAllowedIPs = ${FINAL_ALLOWED_IPS}"
[ -n "${PERSISTENT_KEEPALIVE}" ] && PEER_SECTION+="\nPersistentKeepalive = ${PERSISTENT_KEEPALIVE}"

echo -e "${INTERFACE_SECTION}\n\n${PEER_SECTION}" > "${WG_CONF_PATH}"

log_info "Bringing up WireGuard interface..."
# Rename the interface to wg0 for consistency in routing rules
if ! wg-quick up "${WG_CONF_PATH}"; then
    log_error "Failed to bring up WireGuard interface. Check configuration and logs."
    exit 1
fi
# The device name is taken from the conf file name, so we rename it to wg0 if needed
CONF_BASENAME=$(basename "${WG_CONF_PATH}" .conf)
if [ "$CONF_BASENAME" != "wg0" ] && ip link show "$CONF_BASENAME" >/dev/null 2>&1; then
    ip link set dev "$CONF_BASENAME" name wg0
fi


# --- Step 4: Enter background monitoring loop ---
log_info "WireGuard tunnel is UP. Update strategy: '${UPDATE_STRATEGY}'."
while true; do
    sleep_duration=${UPDATE_INTERVAL}
    if [ "${UPDATE_STRATEGY}" == "auto" ]; then
        sleep_duration=$(get_minimum_ttl "${DOMAINS[@]}")
    fi
    log_info "Next IP check in ${sleep_duration} seconds..."
    sleep "${sleep_duration}"

    log_info "Performing scheduled IP address check for domains..."
    CURRENT_MANAGED_IPS=$(cat "${MANAGED_IPS_PATH}")
    NEW_MANAGED_IPS=$(resolve_domains "${DOMAINS[@]}")

    if [ -z "${NEW_MANAGED_IPS}" ]; then
        log_warn "DNS resolution returned empty. Skipping update to preserve existing routes."
        continue
    fi

    if [ "${CURRENT_MANAGED_IPS}" == "${NEW_MANAGED_IPS}" ]; then
        log_info "No IP changes detected. Current routes are up-to-date."
        continue
    fi

    log_info "IP address change detected. Updating routes..."
    TO_ADD=$(comm -13 <(echo "${CURRENT_MANAGED_IPS}") <(echo "${NEW_MANAGED_IPS}"))
    TO_REMOVE=$(comm -23 <(echo "${CURRENT_MANAGED_IPS}") <(echo "${NEW_MANAGED_IPS}"))

    # Update host routing table
    for IP in $TO_REMOVE; do
        log_info "Removing route: ${IP}"
        ip route del "${IP}" dev wg0 2>/dev/null
    done
    for IP in $TO_ADD; do
        log_info "Adding route: ${IP}"
        ip route add "${IP}" dev wg0
    done

    # Re-build complete AllowedIPs list
    UPDATED_ALL_IPS_ARRAY=()
    [ -n "${PEER_INTERNAL_ADDRESS}" ] && UPDATED_ALL_IPS_ARRAY+=("${PEER_INTERNAL_ADDRESS}")
    [ ${#PEER_ALLOWED_IPS[@]} -gt 0 ] && UPDATED_ALL_IPS_ARRAY+=("${PEER_ALLOWED_IPS[@]}")
    [ -n "${DNS_SERVER}" ] && UPDATED_ALL_IPS_ARRAY+=("${DNS_SERVER}/32")
    UPDATED_ALL_IPS_ARRAY+=($(echo "${NEW_MANAGED_IPS}"))
    FINAL_UPDATED_ALLOWED_IPS=$(printf "%s\n" "${UPDATED_ALL_IPS_ARRAY[@]}" | sort -u | tr '\n' ',' | sed 's/,$//')

    # Update WireGuard peer with new list
    log_info "Updating WireGuard peer configuration..."
    wg set wg0 peer "${PEER_PUBLIC_KEY}" allowed-ips "${FINAL_UPDATED_ALLOWED_IPS}"

    # Update state file
    echo "${NEW_MANAGED_IPS}" > "${MANAGED_IPS_PATH}"
    log_info "Routes and peer configuration successfully updated."
done
