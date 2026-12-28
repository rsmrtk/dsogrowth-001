#!/usr/bin/env bash
# dnsmasq як процес користувача на 127.0.0.1:53535 (не 5353: це порт mDNS, macOS-резолвер на ньому unicast не питає): *.rsmrtk-camp.online -> 127.0.0.1.
# macOS питає його лише для цього домену через /etc/resolver/rsmrtk-camp.online (одноразово, потребує sudo).
set -euo pipefail
STATE="${HOME}/.local/state/dsogrowth"
mkdir -p "$STATE"

if [ -f "$STATE/dnsmasq.pid" ] && kill -0 "$(cat "$STATE/dnsmasq.pid")" 2>/dev/null; then
  echo "dnsmasq вже працює (pid $(cat "$STATE/dnsmasq.pid"))"
else
  /opt/homebrew/opt/dnsmasq/sbin/dnsmasq \
    --conf-file=/dev/null --no-resolv --no-hosts \
    --listen-address=127.0.0.1 --bind-interfaces --port=53535 \
    --address=/rsmrtk-camp.online/127.0.0.1 \
    --pid-file="$STATE/dnsmasq.pid"
  echo "dnsmasq запущено (pid $(cat "$STATE/dnsmasq.pid"))"
fi

RESOLVER=/etc/resolver/rsmrtk-camp.online
if [ ! -f "$RESOLVER" ] || ! grep -q "port 53535" "$RESOLVER"; then
  echo "Потрібен одноразовий крок із sudo:"
  cat <<EOF
  sudo mkdir -p /etc/resolver && printf 'nameserver 127.0.0.1\nport 53535\n' | sudo tee $RESOLVER
EOF
  exit 1
fi
