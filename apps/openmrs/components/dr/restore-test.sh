#!/usr/bin/env bash
# Відновлення з PITR у порожній інстанс і звірка. Виконується в кластері під ServiceAccount restore-test.
set -euo pipefail
SRC=openmrs-db
DST=openmrs-db-restore-test

cleanup() {
  kubectl delete mariadb "$DST" --ignore-not-found --wait=true >/dev/null
  kubectl delete pvc "storage-$DST-0" "storage-$DST-1" --ignore-not-found >/dev/null
}
trap cleanup EXIT
cleanup

# q <под> <SQL>: пароль root береться з env контейнера, у команду не потрапляє
# shellcheck disable=SC2016 # $MARIADB_ROOT_PASSWORD і $0 мають розкритися в поді, а не тут
q() { kubectl exec "$1" -c mariadb -- sh -c 'mariadb -uroot -p"$MARIADB_ROOT_PASSWORD" -N -B -e "$0"' "$2"; }

primary=$(kubectl get mariadb "$SRC" -o jsonpath='{.status.currentPrimary}')
# Найсвіжіший рядок канарки має стати відновлюваним: закрити binlog і чекати, поки агент його заархівує
want=$(q "$primary" "SELECT COALESCE(DATE_FORMAT(MAX(ts),'%Y-%m-%dT%H:%i:%sZ'),'') FROM dr_canary.marker")
[ -n "$want" ] || { echo "FAIL: у dr_canary.marker немає рядків, канарка не працює"; exit 1; }
q "$primary" "FLUSH BINARY LOGS" >/dev/null
T=""
for _ in $(seq 1 90); do
  T=$(kubectl get pitr "$SRC" -o jsonpath='{.status.lastRecoverableTime}')
  [ -n "$T" ] && [[ ! "$T" < "$want" ]] && break
  sleep 10
done
[ -n "$T" ] && [[ ! "$T" < "$want" ]] || { echo "FAIL: за 15 хв lastRecoverableTime ($T) не дійшов до $want"; exit 1; }
backup_time=$(kubectl get physicalbackup "$SRC" -o jsonpath='{.status.lastScheduleTime}')
echo "ціль відновлення: $T (останній повний бекап: $backup_time)"

start=$(date +%s)
kubectl get mariadb "$SRC" -o json | jq --arg t "$T" --arg n "$DST" --arg s "$SRC" '{
  apiVersion, kind,
  metadata: {name: $n, labels: {"dsogrowth/purpose": "restore-test"}},
  # Replay binlog робить агент, а він є лише в топології реплікації (мінімум 2 репліки)
  spec: ((.spec | {image, rootPasswordSecretKeyRef, myCnf, resources, podSecurityContext, securityContext,
                   volumes, volumeMounts,
                   replication: {enabled: true, agent: .replication.agent, initContainer: .replication.initContainer},
                   tls: {enabled: true, required: true,
                   serverCertIssuerRef: .tls.serverCertIssuerRef, clientCertIssuerRef: .tls.clientCertIssuerRef}})
        + {replicas: 2, storage: {size: .spec.storage.size},
           bootstrapFrom: {pointInTimeRecoveryRef: {name: $s}, targetRecoveryTime: $t,
             restoreJob: {resources: {requests: {cpu: "100m", memory: "128Mi"}, limits: {memory: "1Gi"}}}}})
}' | kubectl apply -f - >/dev/null
# Ready стає True ще до відтворення binlog; завершення відновлення означає саме BinlogsReplayed
kubectl wait "mariadb/$DST" --for=condition=BinlogsReplayed --timeout=40m >/dev/null
kubectl wait "mariadb/$DST" --for=condition=Ready --timeout=10m >/dev/null
rto=$(( $(date +%s) - start ))

fail=0
# check <назва> <таблиця> <стовпець id> <стовпець часу>
check() {
  local max cnt src_cnt last
  read -r max cnt last <<<"$(q "$DST-0" "SELECT COALESCE(MAX($3),0), COUNT(*), COALESCE(DATE_FORMAT(MAX($4),'%Y-%m-%dT%H:%i:%sZ'),'-') FROM $2")"
  src_cnt=$(q "$primary" "SELECT COUNT(*) FROM $2 WHERE $3 <= $max")
  if [ "$cnt" -gt 0 ] && [ "$cnt" = "$src_cnt" ]; then
    echo "OK    $1: відновлено $cnt рядків, у першоджерелі до того ж id $src_cnt, останній запис $last"
  else
    echo "FAIL  $1: відновлено $cnt, у першоджерелі $src_cnt"; fail=1
  fi
  LAST=$last
}
check "канарка dr_canary.marker" dr_canary.marker id ts
canary_last=$LAST
if [ "$(q "$primary" "SELECT COUNT(*) FROM information_schema.tables WHERE table_schema='openmrs' AND table_name='patient'")" = 1 ]; then
  check "openmrs.patient" openmrs.patient patient_id date_created
else
  echo "SKIP  openmrs.patient: таблиці ще немає (OpenMRS не розгорнуто)"
fi

if [[ "$canary_last" > "$backup_time" ]]; then
  echo "OK    binlog відтворено: останній рядок канарки ($canary_last) новіший за повний бекап"
else
  echo "FAIL  binlog не відтворено: останній рядок канарки ($canary_last) не новіший за бекап ($backup_time)"; fail=1
fi
# busybox date не розбирає ISO з T, тому формат "YYYY-MM-DD HH:MM:SS"
last_s=${canary_last/T/ }
rpo=$(( $(date -u +%s) - $(date -u -d "${last_s%Z}" +%s) ))
echo "RTO (створення інстансу до BinlogsReplayed і Ready): ${rto}s"
echo "RPO (зараз мінус останній відновлений рядок канарки): ${rpo}s; канарка пише і закриває binlog раз на 300s"
if [ $fail -ne 0 ]; then echo "FAIL: restore-тест"; exit 1; fi
echo "OK: restore-тест пройдено"
