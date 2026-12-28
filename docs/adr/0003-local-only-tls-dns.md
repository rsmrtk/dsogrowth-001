# ADR-0003: лише локально, приватний CA і dnsmasq

Статус: прийнято (2026-12-28, рішення замовника).

## Контекст
ТЗ передбачало Let's Encrypt через DNS-01 у Route 53. Замовник вирішив: AWS не використовувати зовсім, навіть читанням.

## Рішення
- TLS: cert-manager з власним кореневим CA (CA-issuer). Корінь додається в login keychain macOS (дозвіл є); відкат `security delete-certificate` у `make down` і runbook.
- DNS: dnsmasq на Mac резолвить `*.rsmrtk-camp.online` у 127.0.0.1. Імена: `openmrs.`, `openmrs-dev.`, `argocd.`, `grafana.`, `vault.`. Зона Route 53 лишається як є і не використовується.
- Жодних IAM-користувачів і ключів AWS.

## Ціна
- Сертифікатам довіряє лише цей Mac. Імітація; у хмарі це ACME (Let's Encrypt через DNS-01 з IRSA або Pod Identity) або приватний CA (AWS Private CA).
- Імена видно лише з цього Mac.
