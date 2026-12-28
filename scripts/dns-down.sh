#!/usr/bin/env bash
# Зупиняє лише dnsmasq, запущений dns-up.sh (за його pid-файлом).
set -euo pipefail
PIDFILE="${HOME}/.local/state/dsogrowth/dnsmasq.pid"
if [ -f "$PIDFILE" ] && kill -0 "$(cat "$PIDFILE")" 2>/dev/null; then
  kill "$(cat "$PIDFILE")"
  echo "dnsmasq зупинено"
fi
rm -f "$PIDFILE"
