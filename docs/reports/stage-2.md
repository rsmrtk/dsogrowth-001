# Звіт етапу 2: платформа (секрети, політики, Argo CD)

Дата: 2026-12-28. Коміти: `6f91d2a` (маніфести), наступний коміт зі звітом і виправленнями тестів.

## Що піднято

| Компонент | Версія | Простір імен | PSA |
|---|---|---|---|
| Внутрішній CA кластера (cert-manager) | v1.22.0 | cert-manager | restricted |
| OpenBao, static seal, TLS | 2.7.4 (чарт 0.30.9) | openbao | restricted |
| External Secrets Operator | 3.0.0 | external-secrets | restricted |
| Kyverno | 1.20.0 (чарт 3.10.0) | kyverno | restricted |
| Argo CD | 3.6.7 (чарт 10.20.14) | argocd | restricted |

Порядок у `scripts/platform-up.sh`: cert-manager, внутрішній CA, OpenBao (init і налаштування через `scripts/bao-bootstrap.sh`), ESO, root-ca з OpenBao, Envoy Gateway, Kyverno, Argo CD, AppProject, root app.

Рішення: [ADR-0008](../adr/0008-secrets.md) (секрети), [ADR-0010](../adr/0010-delivery.md) (Argo CD), [ADR-0011](../adr/0011-policies.md) (політики).

## Перевірки з виводом

`make test` на живому кластері:
```
без політик: open (очікувано open)
default deny ingress+egress: blocked (очікувано blocked)
egress клієнта дозволено, ingress сервера ще заборонено: blocked (очікувано blocked)
явний дозвіл з обох боків: open (очікувано open)
OK: NetworkPolicy виконується
https://test.rsmrtk-camp.online/ -> 200
http://test.rsmrtk-camp.online/ -> 301 https://test.rsmrtk-camp.online/
issuer= /CN=DSOGrowth-001 Local Root CA/O=DSOGrowth-001
OK: вхід, TLS і редирект працюють
OK    правильний под: прийнято
OK    тег latest без digest: відхилено Kyverno (digest)
OK    без limits.memory: відхилено Kyverno (limits.memory)
OK    runAsNonRoot: false: відхилено Kyverno (runAsNonRoot)
OK    без readOnlyRootFilesystem: відхилено Kyverno (readOnlyRootFilesystem)
OK    без drop ALL: відхилено Kyverno (drop)
OK    Deployment з тегом (autogen): відхилено Kyverno (digest)
OK: політики admission працюють
OpenBao sealed=false
clustersecretstore.external-secrets.io/openbao condition met
externalsecret.external-secrets.io/root-ca condition met
externalsecret.external-secrets.io/argocd-ops-account condition met
Argo root: Synced/Healthy/6f91d2ada364c76485496cedc9e0f9b379360e5f
Argo policies: Synced/Healthy/6f91d2ada364c76485496cedc9e0f9b379360e5f
workload-hardening: ready=true
https://argocd.rsmrtk-camp.online/ -> 200
вхід admin -> 401 (очікувано 401)
вхід ops -> 200 (очікувано 200)
OK: платформа етапу 2 працює
```

Ревізія, яку синхронізував Argo CD (`6f91d2a…`), збігається з комітом у GitHub, тобто політика дійшла до кластера з Git.

Тест політик працює в просторі імен `policy-test` з PSA `baseline`. Перша версія тесту працювала в `smoke` (PSA restricted), і там runAsNonRoot та drop ALL відхиляв PSA ще до Kyverno, тобто Kyverno не перевірявся. Тепер тест вимагає в повідомленні назву політики `workload-hardening`.

`make check`: gitleaks без витоків, shellcheck і yamllint чисті, kubeconform `37 resources … Valid: 37, Invalid: 0, Errors: 0`, дефолтних облікових даних немає.

Інше:
- секрету `argocd-initial-admin-secret` немає;
- 36 подів, усі Running;
- `kubectl top nodes`: разом близько 4,2 GiB пам'яті з 24 GiB VM.

## Зміни поза кластером
- `~/.config/dsogrowth/bao/seal.key`, `init.json`, `~/.config/dsogrowth/argocd-ops.pass` (права 600). Відкат: `make purge`.
- GitHub: публічний репо `rsmrtk/dsogrowth-001`, гілка main.

## Не перевірено
- `make down` і `make up` з нуля разом з етапом 2. Етап встановлено поверх живого кластера етапу 1. Скрипт ідемпотентний, але повний прогін з порожнього кластера ще не робився.
- Автоматичне розпечатування OpenBao після перезапуску пода. Static seal видно в логах (`Auto Seal: static`), але под не перезапускали.
- Ротація секрету через ESO (зміна значення в OpenBao, перевірка оновлення Secret). Сценарій ротації пароля БД планується на етапі 3.
- Самолікування Argo CD при ручній зміні в кластері і відкат через `git revert`. Це перевірка етапу 5.
- Поведінка кластера, коли admission-вебхук Kyverno недоступний.
- Перевірка підпису cosign. Вона з'явиться на етапі 6.

## Відомі прогалини
- Платформні чарти тягнуть образи за тегом, тому їхні простори імен виключені з політики. Це закривається на етапі 6 через дзеркало в GHCR.
- Простори імен платформи (openbao, argocd, external-secrets, kyverno) ще без default-deny NetworkPolicy. Етап 6.
- Root-токен OpenBao не відкликано: він лежить у `init.json` на Mac. У проді його відкликають після налаштування.
- Контролер Argo CD має кластерні права з чарта.
- По одній репліці OpenBao, Kyverno та Argo CD (імітація, див. README).
- Першоджерело кореневого CA лишається файлом на Mac. В OpenBao лежить копія для споживачів у кластері.

## Пастки цього етапу
- `kubectl wait pod/...` одразу після `helm install` StatefulSet падає з NotFound, бо под ще не створено. Треба спершу дочекатися появи пода.
- PSA restricted перекриває частину правил Kyverno, тож тест політики в такому просторі імен може пройти без участі Kyverno.
- `htpasswd -B` видає префікс `$2y`. Argo CD приймає bcrypt з префіксом `$2a`.
