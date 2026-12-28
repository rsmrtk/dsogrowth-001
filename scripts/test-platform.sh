#!/usr/bin/env bash
# Перевірка платформи етапу 2: OpenBao розпечатаний, ESO синхронізує, Argo CD синхронізований з Git, вхід лише через ops.
set -euo pipefail
K="kubectl --context k3d-dsogrowth"
URL=https://argocd.rsmrtk-camp.online
PASS_FILE="${HOME}/.config/dsogrowth/argocd-ops.pass"

sealed=$($K -n openbao exec openbao-0 -- bao status -format=json | jq -r .sealed)
echo "OpenBao sealed=$sealed"; [ "$sealed" = false ]

$K wait --for=condition=Ready clustersecretstore/openbao --timeout=60s
$K -n cert-manager wait --for=condition=Ready externalsecret/root-ca --timeout=60s
$K -n argocd wait --for=condition=Ready externalsecret/argocd-ops-account --timeout=60s

for app in root policies; do
  st=$($K -n argocd get application "$app" -o jsonpath='{.status.sync.status}/{.status.health.status}/{.status.sync.revision}')
  echo "Argo $app: $st"; [[ "$st" == Synced/Healthy/* ]]
done
$K get validatingpolicy workload-hardening -o jsonpath='{.metadata.name}: ready={.status.conditionStatus.ready}{"\n"}'

code=$(curl -s -o /dev/null -w '%{http_code}' "$URL/")
echo "$URL/ -> $code"; [ "$code" = 200 ]

# admin вимкнено: сесія для admin має бути відхилена
code=$(curl -s -o /dev/null -w '%{http_code}' -H 'Content-Type: application/json' \
  -d '{"username":"admin","password":"x"}' "$URL/api/v1/session")
echo "вхід admin -> $code (очікувано 401)"; [ "$code" = 401 ]

# ops: пароль іде з файлу через stdin, у чат і аргументи процесу не потрапляє
code=$(jq -n --rawfile p "$PASS_FILE" '{username: "ops", password: $p}' |
  curl -s -o /dev/null -w '%{http_code}' -H 'Content-Type: application/json' -d @- "$URL/api/v1/session")
echo "вхід ops -> $code (очікувано 200)"; [ "$code" = 200 ]
echo "OK: платформа етапу 2 працює"
