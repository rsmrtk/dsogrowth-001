#!/usr/bin/env bash
# Спільне для скриптів бутстрапу: kubectl з контекстом, port-forward з прибиранням, виклики OpenBao.
# Секрети не друкуються: токен іде заголовком із файлу, тіла запитів теж із файлів у тимчасовій теці 700.
# shellcheck disable=SC2034 # змінні використовують скрипти, що підключають цей файл
CTX=k3d-dsogrowth
K="kubectl --context $CTX"
STATE_DIR="${HOME}/.config/dsogrowth"
umask 077
TMP=$(mktemp -d)
PFS=()
_cleanup() {
  # wait повертає 143 від убитого port-forward; під set -e це стало б кодом виходу скрипта
  for p in ${PFS[@]+"${PFS[@]}"}; do kill "$p" 2>/dev/null || true; wait "$p" 2>/dev/null || true; done
  rm -rf "$TMP"
}
trap _cleanup EXIT

# port_forward <ns> <ресурс> <локальний порт> <порт>
port_forward() {
  $K -n "$1" port-forward "$2" "$3:$4" >/dev/null 2>&1 &
  PFS+=($!)
}

# bao_connect: port-forward до OpenBao і заголовок з root-токеном (потрібен init.json)
bao_connect() {
  $K -n openbao get secret openbao-tls -o jsonpath='{.data.ca\.crt}' | base64 -d >"$TMP/bao-ca.crt"
  port_forward openbao pod/openbao-0 18200 8200
  for _ in $(seq 1 30); do
    curl -s -o /dev/null --cacert "$TMP/bao-ca.crt" https://127.0.0.1:18200/v1/sys/health && break
    sleep 1
  done
  if [ -s "$STATE_DIR/bao/init.json" ]; then
    jq -r '"X-Vault-Token: " + .root_token' "$STATE_DIR/bao/init.json" >"$TMP/bao-hdr"
  fi
}

# bao <шлях API без /v1/> [аргументи curl]
bao() {
  local p=$1; shift
  curl -sS --fail-with-body --cacert "$TMP/bao-ca.crt" -H @"$TMP/bao-hdr" "$@" "https://127.0.0.1:18200/v1/$p"
}

# bao_put <kv-шлях> <json-файл з полями>: записати kv-v2
bao_put() {
  jq '{data: .}' "$2" >"$TMP/put.json"
  bao "secret/data/$1" -X POST -d @"$TMP/put.json" >/dev/null
}

# bao_ensure <kv-шлях> <команда, що друкує json з полями>: записати лише якщо секрету ще немає
bao_ensure() {
  local path=$1; shift
  bao "secret/data/$path" >/dev/null 2>&1 && return 0
  "$@" >"$TMP/gen.json"
  bao_put "$path" "$TMP/gen.json"
  echo "OpenBao: створено $path"
}

# bao_get <kv-шлях> <поле>: значення у stdout (лише для передачі в інший файл чи API, не для друку)
bao_get() {
  bao "secret/data/$1" | jq -r --arg f "$2" '.data.data[$f]'
}
