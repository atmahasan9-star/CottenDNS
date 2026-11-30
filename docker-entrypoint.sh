#!/bin/sh
set -eu

config_path="${COTTENDNS_CONFIG:-/data/server_config.toml}"
chown -R cottendns:cottendns /data
if [ ! -f "$config_path" ]; then
    cp /opt/cottendns/server_config.toml.simple "$config_path"
	chown cottendns:cottendns "$config_path"
fi

if [ -n "${COTTENDNS_DOMAIN:-}" ]; then
    escaped_domain=$(printf '%s' "$COTTENDNS_DOMAIN" | sed 's/[\\&|]/\\&/g')
    sed -i "s|^DOMAIN = .*|DOMAIN = [\"${escaped_domain}\"]|" "$config_path"
fi

# Railway's TCP Proxy forwards to an internal application port. The same
# configured port is used by CottenDNS's UDP and DNS-over-TCP listeners; Railway
# exposes only the TCP side. Preserve the config-file default outside Railway.
listener_port="${COTTENDNS_LISTEN_PORT:-${RAILWAY_TCP_APPLICATION_PORT:-}}"
if [ -n "$listener_port" ]; then
    case "$listener_port" in
        *[!0-9]*) echo "COTTENDNS_LISTEN_PORT must be a numeric TCP port" >&2; exit 2 ;;
    esac
    if [ "$listener_port" -lt 1 ] || [ "$listener_port" -gt 65535 ]; then
        echo "COTTENDNS_LISTEN_PORT must be between 1 and 65535" >&2
        exit 2
    fi
    if [ -n "${PORT:-}" ] && [ "$listener_port" = "$PORT" ]; then
        echo "DNS TCP port and Railway HTTP PORT must be different" >&2
        exit 2
    fi
    sed -i -E "s/^[[:space:]]*UDP_PORT[[:space:]]*=.*/UDP_PORT = ${listener_port}/" "$config_path"
fi

if grep -q 'DOMAIN = \["v.domain.com"\]' "$config_path"; then
    echo "COTTENDNS_DOMAIN must be set for the first start, or edit $config_path" >&2
    exit 2
fi

metrics_address="${COTTENDNS_METRICS_ADDRESS:-0.0.0.0:${PORT:-9090}}"
if [ -n "${PORT:-}" ]; then
    # Railway requires an HTTP health endpoint on PORT. Do not expose the
    # Prometheus or detailed runtime endpoints on its public HTTP domain.
    exec su-exec cottendns:cottendns /usr/local/bin/cottendns-server \
        -config "$config_path" \
        -metrics-address "$metrics_address" \
        -health-only \
        "$@"
fi

exec su-exec cottendns:cottendns /usr/local/bin/cottendns-server \
    -config "$config_path" \
    -metrics-address "$metrics_address" \
    "$@"
