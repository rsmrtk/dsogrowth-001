#!/usr/bin/env bash
# Ініціалізація і налаштування OpenBao. Ідемпотентний: повторний запуск лише оновлює конфіг.
# Секрети не друкуються: токен іде заголовком із файлу, тіла запитів теж із файлів.
set -euo pipefail
CTX=k3d-dsogrowth
K="kubectl --context $CTX"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
STATE="${HOME}/.config/dsogrowth/bao"
CA_DIR="${HOME}/.config/dsogrowth/ca"
ADDR=https://127.0.0.1:18200
umask 077
mkdir -p "$STATE"

tmp=$(mktemp -d)
pf=""
cleanup() { [ -n "$pf" ] && kill "$pf" 2>/dev/null; rm -rf "$tmp"; }
trap cleanup EXIT

$K -n openbao get secret openbao-tls -o jsonpath='{.data.ca\.crt}' | base64 -d >"$tmp/ca.crt"
$K -n openbao port-forward pod/openbao-0 18200:8200 >/dev/null 2>&1 &
pf=$!
for _ in $(seq 1 30); do
  curl -s -o /dev/null --cacert "$tmp/ca.crt" "$ADDR/v1/sys/health" && break
  sleep 1
done

api() { curl -sS --fail-with-body --cacert "$tmp/ca.crt" -H @"$tmp/hdr" "$@"; }

if [ "$(curl -sS --cacert "$tmp/ca.crt" "$ADDR/v1/sys/init" | jq -r .initialized)" != "true" ]; then
  # Static seal: розпечатування автоматичне, init видає recovery-ключі і root-токен
  curl -sS --fail-with-body --cacert "$tmp/ca.crt" -X POST \
    -d '{"recovery_shares":1,"recovery_threshold":1}' "$ADDR/v1/sys/init" >"$STATE/init.json"
  echo "OpenBao ініціалізовано, ключі в $STATE/init.json (600)"
fi
jq -r '"X-Vault-Token: " + .root_token' "$STATE/init.json" >"$tmp/hdr"

for _ in $(seq 1 30); do
  [ "$(curl -sS --cacert "$tmp/ca.crt" "$ADDR/v1/sys/seal-status" | jq -r .sealed)" = "false" ] && break
  sleep 1
done

api "$ADDR/v1/sys/mounts" | jq -e '.data["secret/"]' >/dev/null ||
  api -X POST -d '{"type":"kv","options":{"version":"2"}}' "$ADDR/v1/sys/mounts/secret" >/dev/null
api "$ADDR/v1/sys/auth" | jq -e '.data["kubernetes/"]' >/dev/null ||
  api -X POST -d '{"type":"kubernetes"}' "$ADDR/v1/sys/auth/kubernetes" >/dev/null
# Без token_reviewer_jwt OpenBao в поді перевіряє токени власним ServiceAccount (auth-delegator)
api -X POST -d '{"kubernetes_host":"https://kubernetes.default.svc"}' "$ADDR/v1/auth/kubernetes/config" >/dev/null

jq -n --rawfile p "$ROOT/platform/openbao/policy-eso.hcl" '{policy: $p}' >"$tmp/policy.json"
api -X PUT -d @"$tmp/policy.json" "$ADDR/v1/sys/policies/acl/eso-read" >/dev/null
api -X POST -d '{
  "bound_service_account_names": ["external-secrets"],
  "bound_service_account_namespaces": ["external-secrets"],
  "audience": "openbao",
  "token_policies": ["eso-read"],
  "token_ttl": "1h"
}' "$ADDR/v1/auth/kubernetes/role/external-secrets" >/dev/null

# Кореневий CA: першоджерело лишається на Mac (OpenBao живе й помирає з кластером), споживачі в кластері читають з OpenBao
jq -n --rawfile c "$CA_DIR/root.crt" --rawfile k "$CA_DIR/root.key" '{data: {"tls.crt": $c, "tls.key": $k}}' >"$tmp/ca.json"
api -X POST -d @"$tmp/ca.json" "$ADDR/v1/secret/data/platform/root-ca" >/dev/null

# Пароль облікового запису ops в Argo CD: генерується один раз, далі береться з Mac (імітація менеджера паролів)
PASS_FILE="${HOME}/.config/dsogrowth/argocd-ops.pass"
[ -s "$PASS_FILE" ] || openssl rand -base64 24 | tr -d '\n' >"$PASS_FILE"
# htpasswd дає префікс $2y, Argo CD (Go bcrypt) очікує $2a
bcrypt=$(htpasswd -niBC 10 ops <"$PASS_FILE" | cut -d: -f2 | sed "s/^.2y/\$2a/")
jq -n --rawfile p "$PASS_FILE" --arg b "$bcrypt" '{data: {password: $p, bcrypt: $b}}' >"$tmp/argo.json"
api -X POST -d @"$tmp/argo.json" "$ADDR/v1/secret/data/platform/argocd" >/dev/null

echo "OpenBao налаштовано: kv-v2 secret/, kubernetes auth, роль external-secrets, platform/root-ca, platform/argocd"
