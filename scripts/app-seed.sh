#!/usr/bin/env bash
# Синтетичні демо-пацієнти RefApp (модуль referencedemodata) у порожню БД. Реальних даних немає ніде.
# Ідемпотентно: якщо пацієнти вже є, нічого не робить. Генерація відбувається при наступному старті backend.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck source=scripts/lib.sh
. "$ROOT/scripts/lib.sh"
COUNT="${DEMO_PATIENTS:-50}"
API="https://openmrs.rsmrtk-camp.online/openmrs/ws/rest/v1"
cfg="$TMP/curl.cfg"
printf 'user = "admin:%s"\n' "$($K -n openmrs get secret openmrs-app -o jsonpath='{.data.admin-password}' | base64 -d)" >"$cfg"
api() { curl -sS --fail-with-body -K "$cfg" -H 'Content-Type: application/json' "$@"; }

db_patients() {
  local primary; primary=$($K -n openmrs get mariadb openmrs-db -o jsonpath='{.status.currentPrimary}')
  # shellcheck disable=SC2016 # змінна розкривається в контейнері
  $K -n openmrs exec "$primary" -c mariadb -- sh -c 'mariadb -uroot -p"$MARIADB_ROOT_PASSWORD" -N -B -e "SELECT COUNT(*) FROM openmrs.patient"'
}
have=$(db_patients)
if [ "$have" != 0 ]; then echo "демо-дані вже є"; exit 0; fi
uuid=$(api "$API/systemsetting?q=referencedemodata.createDemoPatientsOnNextStartup" | jq -r '.results[0].uuid')
api -X POST -d "{\"value\": \"$COUNT\"}" "$API/systemsetting/$uuid" >/dev/null
echo "referencedemodata: $COUNT синтетичних пацієнтів при наступному старті, перезапускаю backend"
$K -n openmrs rollout restart deploy/backend
$K -n openmrs rollout status deploy/backend --timeout=40m
echo "пацієнтів у БД після старту: $(db_patients)"
