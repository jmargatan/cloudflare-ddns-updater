#!/usr/bin/env bash
# Install or update cloudflare-ddns on this host: sudo ./install.sh
set -euo pipefail
cd "$(dirname "$0")"

install -m 755 cloudflare-ddns-update /usr/local/bin/cloudflare-ddns-update
install -m 644 cloudflare-ddns.service cloudflare-ddns.timer /etc/systemd/system/

if [[ ! -e /etc/cloudflare-ddns.env ]]; then
  install -m 600 cloudflare-ddns.env.example /etc/cloudflare-ddns.env
  echo "Fill in /etc/cloudflare-ddns.env, then run this again." >&2
  exit 1
fi

systemctl daemon-reload
# One run now, so a wrong token or record ID shows up here, not later.
systemctl start cloudflare-ddns.service
systemctl enable --now cloudflare-ddns.timer
echo "Installed. Last runs: journalctl -u cloudflare-ddns"
