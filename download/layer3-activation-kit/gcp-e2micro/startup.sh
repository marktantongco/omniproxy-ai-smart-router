#!/usr/bin/env bash
# startup.sh — VM-side bootstrap for the GCP e2-micro oc-proxy host.
# Runs as root at first boot via instance metadata. Idempotent: safe on reboot.
# Installs: Node (noble apt, >=18, zero npm deps needed), the pinned dist repo,
# systemd unit (Restart=always), and the outbound-only cloudflared tunnel.
set -euo pipefail

MD() { curl -fsS -H "Metadata-Flavor: Google" "http://metadata.google.internal/computeMetadata/v1/instance/attributes/$1" 2>/dev/null || true; }
TOKEN="$(MD oc-proxy-tunnel-token)"
APIKEY="$(MD oc-proxy-api-key)"
SOFT="$(MD SOFT_DEADLINE_MS)"; SOFT="${SOFT:-300000}"
ABS="$(MD ABSOLUTE_DEADLINE_MS)"; ABS="${ABS:-330000}"

export DEBIAN_FRONTEND=noninteractive
apt-get update -y
apt-get install -y nodejs git curl

# Dedicated runtime user (no login shell).
id -u ocproxy >/dev/null 2>&1 || useradd -r -s /usr/sbin/nologin ocproxy

# Pinned Layer P dist repo (flat layout: server.js + api/ lib/ public/ scripts/).
if [ ! -d /opt/oc-proxy ]; then
  git clone https://github.com/Imarkytanky/oc-proxy-northflank-dist /opt/oc-proxy
fi
chown -R ocproxy:ocproxy /opt/oc-proxy

# Env file (600: holds GATEWAY_API_KEY).
cat > /etc/oc-proxy.env <<EOF
PORT=7860
HOST=0.0.0.0
GATEWAY_API_KEY=${APIKEY}
SOFT_DEADLINE_MS=${SOFT}
ABSOLUTE_DEADLINE_MS=${ABS}
EOF
chmod 600 /etc/oc-proxy.env

cat > /etc/systemd/system/oc-proxy.service <<'EOF'
[Unit]
Description=oc-proxy (Layer P on GCP e2-micro)
After=network-online.target
Wants=network-online.target

[Service]
User=ocproxy
EnvironmentFile=/etc/oc-proxy.env
ExecStart=/usr/bin/node /opt/oc-proxy/server.js
Restart=always
RestartSec=3
NoNewPrivileges=true

[Install]
WantedBy=multi-user.target
EOF
systemctl daemon-reload
systemctl enable --now oc-proxy

# Outbound-only Cloudflare tunnel: origin stays unexposed (no 7860 inbound rule),
# TLS + hostname come free from the CF dashboard config.
if [ -n "$TOKEN" ] && [ ! -f /etc/systemd/system/cloudflared.service ]; then
  curl -fsSL -o /tmp/cloudflared.deb \
    https://github.com/cloudflare/cloudflared/releases/latest/download/cloudflared-linux-amd64.deb
  dpkg -i /tmp/cloudflared.deb || apt-get install -f -y
  cloudflared service install "$TOKEN"
  systemctl enable --now cloudflared 2>/dev/null || true
fi

# Self-gate (PE9 analogue, local only).
sleep 2
if curl -fsS http://127.0.0.1:7860/api/health; then
  echo "[oc-proxy bootstrap] local health OK"
else
  echo "[oc-proxy bootstrap] WARN: local health failed — journalctl -u oc-proxy -e"
fi
