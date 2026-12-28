# Звіт етапу 5: CI/CD і GitOps

Дата: 2026-12-28. Коміти: `d352f8f`, `72699ae`, `57bd610`, `c0bfd7d`, тест `cc2ae11` і revert `d9aa609`.

## Що зроблено
- CI (`.github/workflows/ci.yml`): `make check` (gitleaks, shellcheck, yamllint, kubeconform, kube-linter, checkov, звірка образів з `images/images.txt`, пошук дефолтних паролів у зібраних маніфестах) і самоперевірка воріт сканера.
- Образи (`images.yml`): trivy, дзеркало в GHCR з тим самим digest, SBOM, підпис cosign keyless через OIDC; щотижневий перескан.
- Argo CD: app-of-apps, проєкти `platform` і `openmrs` з білими списками kinds, sync waves (секрети -1, БД 0, бекапи 1, застосунок 2, restore-тест 3), `Prune=false,Delete=false` на БД і PVC.
- prod: ручна синхронізація; dev (`apps/openmrs/overlays/dev`): автосинхронізація з `selfHeal`, свій простір імен, свої секрети, адреса `openmrs-dev.rsmrtk-camp.online`, піднімається `make up ENV=dev`. Захист даних prod (репліка, PITR, бекапи, канарка, restore-тест) винесено в компонент `apps/openmrs/components/dr`; зібраний prod після рефакторингу не змінився (34 ресурси, різниць 0).
- Нотифікації Argo CD (збій синхронізації, Degraded, успішний sync prod) і Alertmanager у Telegram; токен і chat id вводить `make telegram`.
- Renovate: `renovate.json` (Helm-чарти в `platform-up.sh`, образи в `images.txt`, actions за digest; мажорні оновлення лише після схвалення). `make check` падає, якщо маніфести розійшлись з `images.txt`; `make sync-images` узгоджує їх.

## Перевірки з виводом
Доставка і відкат (`scripts/test-gitops.sh`):
```
OK    зміна cc2ae11 у кластері через Argo CD за 92s: maxReplicas=5
OK    revert d9aa609 у кластері за 17s: maxReplicas=4, Argo revision=d9aa609, статус Synced/Healthy
OK: доставка і відкат через Git працюють
```
Як перевірити, що повернулась потрібна ревізія: `kubectl -n argocd get application openmrs-prod -o jsonpath='{.status.sync.revision}'` дорівнює SHA revert-коміту, статус `Synced/Healthy`, і поле в кластері має значення з revert.

CI на GitHub: run `ci` для `72699ae` success, `images` для `72699ae` success (6 образів підписано, SBOM прикріплено). Конфіг Renovate: `renovate-config-validator` → `Config validated successfully`.

## Не перевірено
- Renovate в дії: GitHub App не встановлено (потрібен вхід власника), PR від нього не було.
- Нотифікації доходять у Telegram: бота ще немає, адресат порожній.
- dev-оточення на кластері: маніфести зібрано й перевірено валідаторами, `make up ENV=dev` не запускався.

## Відомі прогалини
- Тестова зміна і її revert лишаються в історії main (два коміти на прогін).
- Синхронізація prod запускається патчем `.operation`, без UI чи CLI Argo; хто запустив, видно в `initiatedBy`.
- AppProject застосовуються скриптом, а не Argo: зміна меж проєкту вимагає `make up`.
