#!/usr/bin/env bash
# Повне прибирання CA: прибирає довіру з keychain і видаляє файли CA.
set -euo pipefail
CN="DSOGrowth-001 Local Root CA"
KEYCHAIN="${HOME}/Library/Keychains/login.keychain-db"

while security find-certificate -c "$CN" "$KEYCHAIN" >/dev/null 2>&1; do
  security delete-certificate -c "$CN" "$KEYCHAIN"
done
rm -rf "${HOME}/.config/dsogrowth/ca"
echo "CA прибрано"
