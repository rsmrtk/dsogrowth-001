#!/usr/bin/env bash
# Ініціалізація і налаштування OpenBao. Ідемпотентний: повторний запуск лише оновлює конфіг,
# наявні згенеровані секрети не перезаписуються.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck source=scripts/lib.sh
. "$ROOT/scripts/lib.sh"
CA_DIR="$STATE_DIR/ca"
mkdir -p "$STATE_DIR/bao"

bao_connect
if [ "$(curl -sS --cacert "$TMP/bao-ca.crt" https://127.0.0.1:18200/v1/sys/init | jq -r .initialized)" != "true" ]; then
  # Static seal: розпечатування автоматичне, init видає recovery-ключі і root-токен
  curl -sS --fail-with-body --cacert "$TMP/bao-ca.crt" -X POST \
    -d '{"recovery_shares":1,"recovery_threshold":1}' https://127.0.0.1:18200/v1/sys/init >"$STATE_DIR/bao/init.json"
  echo "OpenBao ініціалізовано, ключі в $STATE_DIR/bao/init.json (600)"
  jq -r '"X-Vault-Token: " + .root_token' "$STATE_DIR/bao/init.json" >"$TMP/bao-hdr"
fi
for _ in $(seq 1 30); do
  [ "$(bao sys/seal-status | jq -r .sealed)" = "false" ] && break
  sleep 1
done

bao sys/mounts | jq -e '.data["secret/"]' >/dev/null ||
  bao sys/mounts/secret -X POST -d '{"type":"kv","options":{"version":"2"}}' >/dev/null
bao sys/auth | jq -e '.data["kubernetes/"]' >/dev/null ||
  bao sys/auth/kubernetes -X POST -d '{"type":"kubernetes"}' >/dev/null
# Без token_reviewer_jwt OpenBao в поді перевіряє токени власним ServiceAccount (auth-delegator)
bao auth/kubernetes/config -X POST -d '{"kubernetes_host":"https://kubernetes.default.svc"}' >/dev/null

# Кожне сховище ESO має свою роль, свій ServiceAccount і читає лише свій префікс:
# <роль> <ServiceAccount у external-secrets> <префікс kv>
while read -r role sa prefix; do
  jq -n --arg p "$prefix" '{policy: ("path \"secret/data/" + $p + "/*\" {\n  capabilities = [\"read\"]\n}\n")}' >"$TMP/policy.json"
  bao "sys/policies/acl/eso-$prefix" -X PUT -d @"$TMP/policy.json" >/dev/null
  jq -n --arg sa "$sa" --arg p "eso-$prefix" '{
    bound_service_account_names: [$sa], bound_service_account_namespaces: ["external-secrets"],
    audience: "openbao", token_policies: [$p], token_ttl: "1h"}' >"$TMP/role.json"
  bao "auth/kubernetes/role/$role" -X POST -d @"$TMP/role.json" >/dev/null
done <<'EOF'
external-secrets external-secrets platform
eso-storage eso-storage storage
eso-openmrs eso-openmrs openmrs
eso-velero eso-velero velero
eso-monitoring eso-monitoring monitoring
eso-openmrs-dev eso-openmrs-dev openmrs-dev
EOF

# Кореневий CA: першоджерело лишається на Mac (OpenBao живе й помирає з кластером), споживачі в кластері читають з OpenBao
jq -n --rawfile c "$CA_DIR/root.crt" --rawfile k "$CA_DIR/root.key" '{"tls.crt": $c, "tls.key": $k}' >"$TMP/ca.json"
bao_put platform/root-ca "$TMP/ca.json"

# Пароль облікового запису ops в Argo CD: генерується один раз, далі береться з Mac (імітація менеджера паролів)
PASS_FILE="$STATE_DIR/argocd-ops.pass"
[ -s "$PASS_FILE" ] || openssl rand -base64 24 | tr -d '\n' >"$PASS_FILE"
# htpasswd дає префікс $2y, Argo CD (Go bcrypt) очікує $2a
bcrypt=$(htpasswd -niBC 10 ops <"$PASS_FILE" | cut -d: -f2 | sed "s/^.2y/\$2a/")
jq -n --rawfile p "$PASS_FILE" --arg b "$bcrypt" '{password: $p, bcrypt: $b}' >"$TMP/argo.json"
bao_put platform/argocd "$TMP/argo.json"

# Згенеровані секрети. Значення йдуть через env, а не аргументи, тож не видні в списку процесів.
pw() { openssl rand -base64 33 | tr -d '/+=\n' | cut -c1-32; }
gen_garage() { R=$(openssl rand -hex 32) A=$(openssl rand -base64 32) jq -n '{rpc_secret: env.R, admin_token: env.A}'; }
gen_db() {
  R=$(pw) O=$(pw) M=$(pw) C=$(pw) jq -n '{"root-password": env.R, "openmrs-password": env.O,
    "monitoring-password": env.M, "canary-password": env.C}'
}
# SSE-C: 32 байти в base64. Без цього ключа бекапи БД не розшифрувати
gen_ssec() { S=$(openssl rand -base64 32) jq -n '{"customer-key": env.S}'; }
# Без цього Velero взяв би вбудований статичний пароль репозиторію Kopia
gen_kopia() { P=$(pw) jq -n '{"repository-password": env.P}'; }
# Політика паролів OpenMRS вимагає великі й малі літери та цифру: суфікс гарантує їх
gen_app() { P="$(pw)Aa1" jq -n '{"admin-password": env.P}'; }
bao_ensure storage/garage gen_garage
bao_ensure openmrs/db gen_db
bao_ensure openmrs/backup-ssec gen_ssec
bao_ensure velero/kopia gen_kopia
bao_ensure openmrs/app gen_app
# dev має власні секрети: компрометація dev не відкриває prod
bao_ensure openmrs-dev/db gen_db
bao_ensure openmrs-dev/app gen_app
gen_grafana() { P=$(pw) jq -n '{"admin-user": "admin", "admin-password": env.P}'; }
bao_ensure monitoring/grafana gen_grafana
# Порожній токен означає "Telegram не налаштовано"; справжні значення кладе `make telegram`
gen_telegram() { jq -n '{"bot-token": "", "chat-id": "0"}'; }
bao_ensure monitoring/telegram gen_telegram
bao_ensure platform/telegram gen_telegram

echo "OpenBao налаштовано: kv-v2, kubernetes auth, ролі ESO (platform, storage, openmrs, velero, monitoring, openmrs-dev), секрети"
