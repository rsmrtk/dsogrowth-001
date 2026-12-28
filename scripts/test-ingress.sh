#!/usr/bin/env bash
# Тестовий под через Gateway на https://test.rsmrtk-camp.online: DNS через dnsmasq, TLS перевіряє системна довіра macOS.
set -euo pipefail
K="kubectl --context k3d-dsogrowth"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
HOST=test.rsmrtk-camp.online

$K apply -f "$ROOT/tests/ingress/smoke.yaml" >/dev/null
$K -n smoke rollout status deploy/echo --timeout=180s >/dev/null

echo "DNS: $(dscacheutil -q host -a name "$HOST" | awk '/ip_address/{print $2}')"

# curl без --cacert і без -k: має пройти лише якщо корінь довірений у keychain
code=""
for _ in $(seq 1 20); do
  code=$(curl -sS -o /dev/null -w '%{http_code}' "https://${HOST}/" || true)
  [ "$code" = "200" ] && break
  sleep 3
done
echo "https://${HOST}/ -> ${code}"
[ "$code" = "200" ]

redirect=$(curl -sS -o /dev/null -w '%{http_code} %{redirect_url}' "http://${HOST}/")
echo "http://${HOST}/ -> ${redirect}"
[ "${redirect%% *}" = "301" ]

echo "Сертифікат:"
# s_client (LibreSSL) повертає ненульовий код після закриття stdin навіть при успішному рукостисканні
pem=$(openssl s_client -connect 127.0.0.1:443 -servername "$HOST" </dev/null 2>/dev/null || true)
printf '%s\n' "$pem" | openssl x509 -noout -issuer -enddate -text | grep -E "issuer=|notAfter|DNS:"
printf '%s\n' "$pem" | openssl x509 -noout -issuer | grep -q "DSOGrowth-001 Local Root CA"
echo "OK: вхід, TLS і редирект працюють"
