# Звіт етапу 6: безпека

Дата: 2026-12-28. Коміти: `550bcd4`, `7b4535a`, `72699ae`, `fe682c8`. Рішення: [ADR-0011](../adr/0011-policies.md), [ADR-0012](../adr/0012-supply-chain.md).

## Що зроблено
- NetworkPolicy в `openmrs`: дефолтний deny ingress; frontend приймає лише від Envoy і нікуди не ходить; backend приймає від Envoy і моніторингу, ходить лише в MariaDB, DNS і колектор OTLP; MariaDB приймає від своїх подів, оператора і моніторингу.
- Kyverno: `workload-hardening` (digest, requests/limits, non-root, read-only FS, drop ALL), `trusted-registry` (лише `ghcr.io/rsmrtk/dsogrowth-001/`), `verify-signatures` (підпис cosign саме нашим workflow, запис у Rekor).
- Rate limit на вході (`BackendTrafficPolicy`, 400 запитів/с на под Envoy).
- CI: ворота trivy (CRITICAL з виправленням), самоперевірка воріт на образі з відомими CVE.

## Перевірки з виводом
Зламана специфікація не проходить admission (`scripts/test-policy.sh`, етап 2) і ланцюг постачання (`scripts/test-supply-chain.sh`):
```
OK    образ з Docker Hub напряму: відхилено (дозволені лише образи з ghcr.io/rsmrtk/dsogrowth-001/)
OK    непідписаний образ у нашому реєстрі: відхилено (не підписаний)
OK    підписаний CI образ з дзеркала: пропущено
OK: ланцюг постачання перевіряється на admission
```
Образ з критичною вразливістю не проходить CI: job `scan-gate-selftest` сканує `nginx:1.16.1@sha256:d20aa6d1…` і проходить лише тоді, коли ворота падають; run `ci` для `72699ae`: success. Ворота на реальних образах уже раз зупинили CI: MariaDB 10.11.7 (gosu) і backend (Spring, Tomcat) мали CRITICAL з виправленням; MariaDB оновлено до 10.11.20, для backend винесено винятки з терміном.

Rate limit: `BackendTrafficPolicy openmrs-ratelimit` `Accepted=True`.

## Не перевірено
- Спрацювання rate limit (навантаження 400+ запитів/с не подавалось).
- Перевірка підпису без інтернету (Kyverno ходить у GHCR, Rekor і TUF Sigstore онлайн).
- Блокування входу OpenMRS після 7 невдалих спроб (налаштування upstream, не тестувалось).

## Відомі прогалини
- Egress подів MariaDB відкритий.
- Простори імен `monitoring` і `velero` поза `workload-hardening` і перевіркою підписів.
- Винятки trivy: 11 CVE з терміном до 2027-01-31 і 2027-03-31; після терміну CI знову впаде, доки не оновиться upstream.
- Falco, Trivy Operator, WAF відкладено (ADR-0014).
