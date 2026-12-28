#!/usr/bin/env bash
# Записує токен Telegram-бота і chat id в OpenBao (monitoring/telegram, platform/telegram) і підписує Argo CD. Токен вводиться без відлуння,
# тож не потрапляє ні в історію shell, ні в аргументи процесів. ESO оновить конфіг Alertmanager за ≤5 хв.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck source=scripts/lib.sh
. "$ROOT/scripts/lib.sh"
read -rsp "Токен бота (від @BotFather): " token; echo
read -rp "chat id (число, для групи з мінусом): " chat
[[ "$chat" =~ ^-?[0-9]+$ ]] || { echo "chat id має бути числом"; exit 1; }
bao_connect
T="$token" C="$chat" jq -n '{"bot-token": env.T, "chat-id": env.C}' >"$TMP/tg.json"
bao_put monitoring/telegram "$TMP/tg.json"
bao_put platform/telegram "$TMP/tg.json"
# Argo CD: збій синхронізації і Degraded для всіх застосунків обох проєктів, успішний sync лише для prod
for p in openmrs platform; do
  $K -n argocd annotate appproject "$p" --overwrite \
    "notifications.argoproj.io/subscribe.on-sync-failed.telegram=$chat" \
    "notifications.argoproj.io/subscribe.on-health-degraded.telegram=$chat" >/dev/null
done
$K -n argocd annotate application openmrs-prod --overwrite "notifications.argoproj.io/subscribe.on-sync-succeeded.telegram=$chat" >/dev/null
$K -n argocd annotate externalsecret argocd-notifications-secret force-sync="$(date +%s)" --overwrite >/dev/null
$K -n monitoring annotate externalsecret alertmanager-dsogrowth force-sync="$(date +%s)" --overwrite >/dev/null
echo "Telegram налаштовано; перевірка: тестовий алерт прийде після make test-alert"
