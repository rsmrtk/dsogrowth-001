#!/usr/bin/env bash
# Етап 5: зміна в Git доходить до кластера через Argo CD, відкат через git revert.
# Тестова зміна: maxReplicas HPA frontend 4 -> 5 (безпечна, поди не перезапускаються).
# Скрипт робить два коміти в main (зміна і revert) і пушить їх; кластер змінює лише Argo CD.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck source=scripts/lib.sh
. "$ROOT/scripts/lib.sh"
cd "$ROOT"
F=apps/openmrs/base/app/frontend.yaml
APP=openmrs-prod
[ -z "$(git status --porcelain)" ] || { echo "FAIL: робоче дерево не чисте"; exit 1; }
git pull -q --ff-only origin main

sync() {  # sync <sha>: prod синхронізується вручну, тож запускаємо операцію і чекаємо саме цієї ревізії
  $K -n argocd annotate application "$APP" argocd.argoproj.io/refresh=hard --overwrite >/dev/null
  until [ "$($K -n argocd get application "$APP" -o jsonpath='{.status.sync.revision}')" = "$1" ]; do sleep 3; done
  $K -n argocd patch application "$APP" --type merge \
    -p "{\"operation\":{\"initiatedBy\":{\"username\":\"test-gitops\"},\"sync\":{\"revision\":\"$1\"}}}" >/dev/null
  until [ "$($K -n argocd get application "$APP" -o jsonpath='{.status.operationState.syncResult.revision}/{.status.operationState.phase}')" = "$1/Succeeded" ]; do
    [ "$($K -n argocd get application "$APP" -o jsonpath='{.status.operationState.phase}')" != Failed ] || { echo "FAIL: sync $1"; exit 1; }
    sleep 3
  done
}
hpa_max() { $K -n openmrs get hpa frontend -o jsonpath='{.spec.maxReplicas}'; }

before=$(hpa_max)
[ "$before" = 4 ] || { echo "FAIL: очікувалось maxReplicas=4, у кластері $before"; exit 1; }
sed -i.bak 's/^  maxReplicas: 4$/  maxReplicas: 5/' "$F" && rm -f "$F.bak"
git commit -qam "test-gitops: maxReplicas frontend 5 (перевірка доставки через Argo CD)"
git push -q origin main
change=$(git rev-parse HEAD)
t0=$(date +%s)
sync "$change"
[ "$(hpa_max)" = 5 ] || { echo "FAIL: зміна не дійшла до кластера"; exit 1; }
echo "OK    зміна ${change:0:7} у кластері через Argo CD за $(( $(date +%s) - t0 ))s: maxReplicas=$(hpa_max)"

git revert --no-edit HEAD >/dev/null
git push -q origin main
revert=$(git rev-parse HEAD)
t0=$(date +%s)
sync "$revert"
rev=$($K -n argocd get application "$APP" -o jsonpath='{.status.sync.revision}')
if [ "$(hpa_max)" != 4 ] || [ "$rev" != "$revert" ]; then
  echo "FAIL: відкат не відбувся (revision $rev, maxReplicas $(hpa_max))"; exit 1
fi
echo "OK    revert ${revert:0:7} у кластері за $(( $(date +%s) - t0 ))s: maxReplicas=$(hpa_max), Argo revision=${rev:0:7}, статус $($K -n argocd get application "$APP" -o jsonpath='{.status.sync.status}/{.status.health.status}')"
echo "OK: доставка і відкат через Git працюють"
