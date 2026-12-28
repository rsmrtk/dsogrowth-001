#!/usr/bin/env bash
# Етап 7: штучний збій (backend зменшено до 0 реплік) має запалити page-алерт OpenMRSAvailabilityBudgetBurnFast
# в Alertmanager. Після перевірки backend повертається. Застосунок недоступний ~10-15 хв.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck source=scripts/lib.sh
. "$ROOT/scripts/lib.sh"
ALERT=OpenMRSAvailabilityBudgetBurnFast
restore() { $K -n openmrs scale deploy/backend --replicas=1 >/dev/null; }
trap 'restore; _cleanup' EXIT
port_forward monitoring svc/kube-prometheus-stack-alertmanager 19093 9093
sleep 3
active() { curl -sf "http://127.0.0.1:19093/api/v2/alerts?active=true&filter=alertname%3D%22$ALERT%22" | jq 'length'; }

# Алерт міг лишитись від попереднього простою (rollout backend): чекаємо, поки вікно 5m очиститься
w=$(date +%s)
until [ "$(active)" = 0 ]; do
  [ $(( $(date +%s) - w )) -lt 1200 ] || { echo "FAIL: $ALERT активний ще до збою і не згасає 20 хв"; exit 1; }
  sleep 15
done
start=$(date +%s)
$K -n openmrs scale deploy/backend --replicas=0 >/dev/null
echo "$(date -u +%H:%M:%S) збій: backend зменшено до 0"
until [ "$(active)" -gt 0 ]; do
  [ $(( $(date +%s) - start )) -lt 1200 ] || { echo "FAIL: алерт не спрацював за 20 хв"; exit 1; }
  sleep 15
done
fired=$(( $(date +%s) - start ))
curl -sf "http://127.0.0.1:19093/api/v2/alerts?active=true&filter=alertname%3D%22$ALERT%22" \
  | jq -r '.[0] | "алерт: \(.labels.alertname) severity=\(.labels.severity) receivers=\([.receivers[].name]|join(",")) runbook=\(.annotations.runbook_url)"'
echo "$(date -u +%H:%M:%S) алерт активний в Alertmanager через ${fired}s після збою"
restore
$K -n openmrs rollout status deploy/backend --timeout=30m >/dev/null
echo "$(date -u +%H:%M:%S) backend знову Ready через $(( $(date +%s) - start ))s від початку збою"
echo "OK: алерт спрацював на штучний збій"
