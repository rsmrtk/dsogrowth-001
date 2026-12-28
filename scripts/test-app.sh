#!/usr/bin/env bash
# Етап 4: вхід, створення синтетичного пацієнта і пошук через REST API OpenMRS за тим самим входом, що й браузер.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck source=scripts/lib.sh
. "$ROOT/scripts/lib.sh"
BASE="https://openmrs.rsmrtk-camp.online/openmrs"
API="$BASE/ws/rest/v1"
fail=0

pass_file="$TMP/admin.pass"
$K -n openmrs get secret openmrs-app -o jsonpath='{.data.admin-password}' | base64 -d >"$pass_file"
curl_cfg="$TMP/curl.cfg"
# Пароль іде через файл конфігурації curl, а не через аргументи (не видно в ps)
printf 'user = "admin:%s"\n' "$(cat "$pass_file")" >"$curl_cfg"
api() { curl -sS --fail-with-body -K "$curl_cfg" -H 'Content-Type: application/json' "$@"; }

code=$(curl -s -o /dev/null -w '%{http_code}' "https://openmrs.rsmrtk-camp.online/")
loc=$(curl -s -o /dev/null -w '%{redirect_url}' "https://openmrs.rsmrtk-camp.online/")
echo "корінь: $code -> $loc"
spa=$(curl -s -o /dev/null -w '%{http_code}' "$BASE/spa/home")
hsts=$(curl -sI "$BASE/spa/home" | grep -ci '^strict-transport-security')
echo "SPA: $spa, HSTS: $hsts"
if [ "$spa" != 200 ] || [ "$hsts" != 1 ]; then fail=1; fi

auth=$(api "$API/session" | jq -r .authenticated)
echo "вхід admin з паролем з OpenBao: authenticated=$auth"
[ "$auth" = true ] || fail=1
default=$(curl -s -u 'admin:Admin123' "$API/session" | jq -r .authenticated) # gitleaks:allow (перевірка, що дефолтний пароль upstream НЕ працює)
echo "вхід admin з дефолтним паролем upstream: authenticated=$default"
[ "$default" = false ] || fail=1

# Ідентифікатор генерує idgen, як у формі реєстрації
idtype=$(api "$API/patientidentifiertype" | jq -r '.results[] | select(.display == "OpenMRS ID") | .uuid')
source_uuid=$(api "$API/idgen/identifiersource" | jq -r '[.results[] | select(.display | startswith("OpenMRS ID - Generator"))][0].uuid')
ident=$(api -X POST -d '{}' "$API/idgen/identifiersource/$source_uuid/identifier" | jq -r .identifier)
location=$(api "$API/location?tag=Login%20Location" | jq -r '.results[0].uuid')
family="Synthtest$(date +%s)"
body=$(jq -n --arg f "$family" --arg i "$ident" --arg t "$idtype" --arg l "$location" '{
  person: {names: [{givenName: "Synthetic", familyName: $f}], gender: "F", birthdate: "1990-01-01"},
  identifiers: [{identifier: $i, identifierType: $t, location: $l, preferred: true}]}')
uuid=$(api -X POST -d "$body" "$API/patient" | jq -r .uuid)
echo "створено синтетичного пацієнта Synthetic $family, OpenMRS ID $ident"

found=$(api "$API/patient?q=$family" | jq -r '[.results[] | select(.uuid == "'"$uuid"'")] | length')
echo "пошук за прізвищем $family: знайдено $found"
[ "$found" = 1 ] || fail=1
primary=$($K -n openmrs get mariadb openmrs-db -o jsonpath='{.status.currentPrimary}')
# shellcheck disable=SC2016 # змінна розкривається в контейнері
total=$($K -n openmrs exec "$primary" -c mariadb -- sh -c 'mariadb -uroot -p"$MARIADB_ROOT_PASSWORD" -N -B -e "SELECT COUNT(*) FROM openmrs.patient"')
echo "пацієнтів у БД: $total"

if [ "$fail" != 0 ]; then echo "FAIL"; exit 1; fi
echo "OK: застосунок працює"
