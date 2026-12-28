#!/usr/bin/env bash
# UI-тест у headless Chromium (Playwright): вхід, реєстрація синтетичного пацієнта, пошук. Знімки в .build/ui/.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT/e2e"
[ -d node_modules/playwright ] || npm ci --ignore-scripts --no-audit --no-fund --silent
# Браузер: PW_EXECUTABLE або браузер Playwright з кешу (npx playwright install chromium-headless-shell)
mkdir -p "$ROOT/.build/ui"
OMRS_ADMIN_PASSWORD="$(kubectl --context k3d-dsogrowth -n openmrs get secret openmrs-app -o jsonpath='{.data.admin-password}' | base64 -d)" \
  OUT="$ROOT/.build/ui" node ui.mjs
echo "знімки: $ROOT/.build/ui"
