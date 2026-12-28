# ADR-0012: ланцюг постачання і прийняті ризики сканерів

Статус: прийнято (2026-12-28, етапи 5-6).

## Рішення
- Усі образи, що працюють у `openmrs`, беруться лише з `ghcr.io/rsmrtk/dsogrowth-001/*` за digest. Список: `images/images.txt`.
- Workflow `images.yml` на кожен образ: trivy (ворота: CRITICAL з наявним виправленням), `crane copy` з тим самим digest,
  SBOM (syft, SPDX) як атестація cosign, підпис cosign keyless через OIDC GitHub Actions. Ключів підпису немає ніде.
- Kyverno в просторах імен з міткою `images.dsogrowth.io/verify=true`:
  `trusted-registry` (ValidatingPolicy) відхиляє будь-який інший реєстр, `verify-signatures` (ImageValidatingPolicy)
  перевіряє підпис з ідентичністю `https://github.com/rsmrtk/dsogrowth-001/.github/workflows/images.yml@refs/heads/main`
  і записом у Rekor.
- Actions закріплені за повним SHA, `permissions: {}` на рівні workflow, мінімальні права на рівні job;
  бінарники в CI завантажуються з фіксованими версіями і звіряються з sha256 у `scripts/ci-tools.sh`.
- Самоперевірка воріт: job `scan-gate-selftest` сканує nginx 1.16.1 і падає, якщо ворота його пропустили.
- `make check` (і CI): gitleaks, shellcheck, yamllint, kubeconform, kube-linter, checkov.

## Прийняті ризики
- `security/trivyignore.yaml`: CRITICAL у Spring 5.3 і Tomcat 9.0.120 образу backend upstream (фікс лише з новим
  ядром OpenMRS або новим базовим образом) і в `gosu` образу mariadb (не виконується: под стартує від uid 999).
  Кожен виняток має `expired_at`; після нього CI знову падає. Щотижневий перескан за розкладом.
- checkov: свідомо пропущено CKV_K8S_11 (ліміт CPU: throttling гірший за спільне використання CPU на локальному стенді),
  CKV_K8S_35 (секрети в env: скрипти upstream-образів читають лише env), CKV_K8S_40 (uid нижче 10000: фіксовані uid образів).
- NetworkPolicy: вихід подів БД відкритий (агент оператора ходить у Kubernetes API і Garage; точне правило на API
  server у Cilium потребує CiliumNetworkPolicy з `toEntities: kube-apiserver`). Вихід frontend заборонено повністю, backend лише до БД, DNS і колектора.
- Простори імен `monitoring` і `velero` виключені з `workload-hardening`: чарти upstream з тегами, node-exporter і
  node-agent Velero потребують hostPath. Образи там не перевіряються на підпис.
- Kyverno перевіряє підпис онлайн (GHCR, Rekor, TUF Sigstore): без інтернету нові поди в `openmrs` не стартують.

## Перевірки
- `scripts/test-supply-chain.sh` (у `make test`): Docker Hub відхилено, непідписаний образ з нашого реєстру відхилено, підписаний пропущено.
- `scripts/test-policy.sh`: 7 порушень `workload-hardening` відхиляються.
