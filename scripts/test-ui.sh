#!/usr/bin/env bash
# UI-тест у headless Chromium (Playwright): вхід, реєстрація синтетичного пацієнта, пошук. Знімки в .build/ui/.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT/e2e"
[ -d node_modules/playwright ] || npm ci --ignore-scripts --no-audit --no-fund --silent
# Браузер: PW_EXECUTABLE, інакше браузер своєї версії Playwright, інакше будь-який headless shell з кешу Playwright
if [ -z "${PW_EXECUTABLE:-}" ] && ! node -e 'const {chromium}=require("playwright");process.exit(require("fs").existsSync(chromium.executablePath())?0:1)' 2>/dev/null; then
  PW_EXECUTABLE=$(find "$HOME/Library/Caches/ms-playwright" "$HOME/.cache/ms-playwright" -type f -name chrome-headless-shell 2>/dev/null | sort | tail -1 || true)
  [ -n "$PW_EXECUTABLE" ] || npx playwright install chromium-headless-shell
  export PW_EXECUTABLE
fi
mkdir -p "$ROOT/.build/ui"
OMRS_ADMIN_PASSWORD="$(kubectl --context k3d-dsogrowth -n openmrs get secret openmrs-app -o jsonpath='{.data.admin-password}' | base64 -d)" \
  OUT="$ROOT/.build/ui" node ui.mjs
echo "знімки: $ROOT/.build/ui"
