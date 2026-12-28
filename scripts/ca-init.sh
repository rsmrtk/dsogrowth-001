#!/usr/bin/env bash
# Один раз створює локальний кореневий CA поза Git і довіряє йому в login keychain.
# Ключ CA живе у ~/.config/dsogrowth/ca (імітація менеджера секретів, ADR-0003), тож make down/up не вимагає повторної довіри.
set -euo pipefail

CA_DIR="${HOME}/.config/dsogrowth/ca"
CN="DSOGrowth-001 Local Root CA"
KEYCHAIN="${HOME}/Library/Keychains/login.keychain-db"

mkdir -p "$CA_DIR"
chmod 700 "$CA_DIR"

if [ ! -f "$CA_DIR/root.key" ]; then
  openssl ecparam -name prime256v1 -genkey -noout -out "$CA_DIR/root.key"
  chmod 600 "$CA_DIR/root.key"
  # nameConstraints: CA може підписувати лише *.rsmrtk-camp.online, навіть якщо ключ витече
  openssl req -x509 -new -key "$CA_DIR/root.key" -sha256 -days 3650 \
    -subj "/CN=${CN}/O=DSOGrowth-001" \
    -addext "basicConstraints=critical,CA:TRUE,pathlen:0" \
    -addext "keyUsage=critical,keyCertSign,cRLSign" \
    -addext "nameConstraints=critical,permitted;DNS:rsmrtk-camp.online,permitted;DNS:.rsmrtk-camp.online" \
    -out "$CA_DIR/root.crt"
  echo "Створено корінь CA: $CA_DIR/root.crt"
fi

if security find-certificate -c "$CN" "$KEYCHAIN" >/dev/null 2>&1; then
  echo "Корінь CA вже в keychain"
else
  echo "Додаю корінь CA в login keychain (macOS попросить підтвердження)"
  security add-trusted-cert -r trustRoot -p ssl -k "$KEYCHAIN" "$CA_DIR/root.crt"
fi
