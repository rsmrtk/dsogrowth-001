#!/usr/bin/env bash
# Етап 8: DR-вправа з виміром RTO і RPO (ADR-0006, docs/reports/stage-8.md).
#   A. Втрата пода primary MariaDB: час до нового primary і до відповіді застосунку, чи загубились підтверджені записи.
#   B. Втрата тому /openmrs/data разом з Deployment backend: відновлення з Velero, які файли повернулись.
# Застосунок недоступний під час вправи (A: ~1-2 хв, B: старт backend ~5-15 хв).
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck source=scripts/lib.sh
. "$ROOT/scripts/lib.sh"
API="https://openmrs.rsmrtk-camp.online/openmrs/ws/rest/v1"
N=openmrs
now() { date +%s; }
ts() { date -u +%H:%M:%S; }
# shellcheck disable=SC2016 # змінні розкриваються в поді
sql() { $K -n $N exec "$1" -c mariadb -- sh -c 'mariadb -uroot -p"$MARIADB_ROOT_PASSWORD" -N -B -e "$0"' "$2"; }
primary() { $K -n $N get mariadb openmrs-db -o jsonpath='{.status.currentPrimary}'; }
$K -n $N get secret openmrs-app -o jsonpath='{.data.admin-password}' | base64 -d | xargs -0 printf 'user = "admin:%s"\n' >"$TMP/curl.cfg"
app_ok() { [ "$(curl -s -m 10 -K "$TMP/curl.cfg" "$API/patient?q=Synthetic&v=default&limit=1" -o /dev/null -w '%{http_code}')" = 200 ]; }
wait_until() { local limit=$1; shift; local s; s=$(now); until "$@"; do [ $(( $(now) - s )) -lt "$limit" ] || return 1; sleep 2; done; }

app_ok || { echo "FAIL: застосунок не відповідає до вправи"; exit 1; }

echo "== A. Втрата пода primary MariaDB"
old=$(primary)
sql "$old" "CREATE TABLE IF NOT EXISTS dr_canary.drill (id BIGINT AUTO_INCREMENT PRIMARY KEY, ts TIMESTAMP(3) DEFAULT CURRENT_TIMESTAMP(3))"
# 20 підтверджених записів, останній за мить до збою: що з них переживе failover, і є RPO
for _ in $(seq 20); do sql "$old" "INSERT INTO dr_canary.drill () VALUES ()"; done
last=$(sql "$old" "SELECT MAX(id) FROM dr_canary.drill")
echo "$(ts) primary $old, останній підтверджений запис id=$last"
t0=$(now)
$K -n $N delete pod "$old" --grace-period=0 --force >/dev/null 2>&1
echo "$(ts) под $old видалено примусово (аварія вузла)"
wait_until 600 sh -c "[ \"\$($K -n $N get mariadb openmrs-db -o jsonpath='{.status.currentPrimary}')\" != '$old' ]" \
  || { echo "FAIL: failover не відбувся за 10 хв"; exit 1; }
new=$(primary)
wait_until 300 sql "$new" "INSERT INTO dr_canary.drill () VALUES ()" >/dev/null || { echo "FAIL: новий primary не приймає запис"; exit 1; }
db_rto=$(( $(now) - t0 ))
echo "$(ts) новий primary $new приймає записи: RTO бази ${db_rto}s"
wait_until 600 app_ok || { echo "FAIL: застосунок не відповів за 10 хв після failover"; exit 1; }
app_rto=$(( $(now) - t0 ))
lost=$(sql "$new" "SELECT $last - COUNT(*) FROM dr_canary.drill WHERE id <= $last")
echo "$(ts) застосунок відповідає: RTO застосунку ${app_rto}s; втрачено підтверджених записів: $lost"
wait_until 900 sh -c "$K -n $N wait --for=condition=Ready mariadb/openmrs-db --timeout=10s >/dev/null 2>&1" \
  && echo "$(ts) MariaDB знову Ready: старий под повернувся репліком"

echo "== B. Втрата тому /openmrs/data (Velero)"
bpod=$($K -n $N get pod -l app.kubernetes.io/name=openmrs-backend -o jsonpath='{.items[0].metadata.name}')
$K -n $N exec "$bpod" -c backend -- sh -c 'date -u +%FT%TZ > /openmrs/data/dr-before-backup'
files_before=$($K -n $N exec "$bpod" -c backend -- sh -c 'find /openmrs/data -type f | wc -l')
B="openmrs-data-drill-$(now)"
$K apply -f - >/dev/null <<YAML
apiVersion: velero.io/v1
kind: Backup
metadata: { name: $B, namespace: velero }
spec:
  includedNamespaces: [$N]
  excludedResources: [secrets]
  labelSelector: { matchLabels: { app.kubernetes.io/name: openmrs-backend } }
  ttl: 24h0m0s
YAML
$K -n velero wait --for=jsonpath='{.status.phase}'=Completed "backups.velero.io/$B" --timeout=600s >/dev/null
backup_at=$(now)
echo "$(ts) бекап $B Completed, файлів на томі: $files_before"
sleep 30
$K -n $N exec "$bpod" -c backend -- sh -c 'date -u +%FT%TZ > /openmrs/data/dr-after-backup'
t0=$(now)
rpo=$(( t0 - backup_at ))
$K -n $N delete deploy backend --wait=true >/dev/null
$K -n $N delete pvc openmrs-data --wait=true >/dev/null
echo "$(ts) аварія: Deployment backend і PVC openmrs-data видалено (том втрачено)"
$K apply -f - >/dev/null <<YAML
apiVersion: velero.io/v1
kind: Restore
metadata: { name: $B, namespace: velero }
spec:
  backupName: $B
  includedResources: [deployments, replicasets, pods, persistentvolumeclaims, persistentvolumes]
YAML
$K -n velero wait --for=jsonpath='{.status.phase}'=Completed "restores.velero.io/$B" --timeout=900s >/dev/null
echo "$(ts) Velero restore Completed за $(( $(now) - t0 ))s"
$K -n $N rollout status deploy/backend --timeout=40m >/dev/null
wait_until 600 app_ok || { echo "FAIL: застосунок не відповів після відновлення"; exit 1; }
vol_rto=$(( $(now) - t0 ))
bpod=$($K -n $N get pod -l app.kubernetes.io/name=openmrs-backend -o jsonpath='{.items[0].metadata.name}')
files_after=$($K -n $N exec "$bpod" -c backend -- sh -c 'find /openmrs/data -type f | wc -l')
has_before=$($K -n $N exec "$bpod" -c backend -- sh -c 'test -f /openmrs/data/dr-before-backup && echo так || echo ні')
has_after=$($K -n $N exec "$bpod" -c backend -- sh -c 'test -f /openmrs/data/dr-after-backup && echo так || echo ні')
echo "$(ts) застосунок відповідає: RTO тому ${vol_rto}s; файлів до $files_before, після $files_after"
echo "      файл, записаний до бекапу, повернувся: $has_before; записаний після бекапу: $has_after (очікувано ні, RPO ${rpo}s)"
[ "$has_before" = так ] || { echo "FAIL: дані з бекапу не повернулись"; exit 1; }

echo
echo "ПІДСУМОК"
echo "  A. failover БД:      RTO бази ${db_rto}s, RTO застосунку ${app_rto}s, втрачено підтверджених записів $lost із 20"
echo "  B. том /openmrs/data: RTO ${vol_rto}s, RPO дорівнює віку останнього бекапу (у вправі ${rpo}s; за розкладом до 24 год)"
