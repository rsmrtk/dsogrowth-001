# Етап 1: кластер і мережа (2026-12-28)

## Перевірено
- `make down` → `make up` з нуля: exit 0 за 255 с, без ручних кроків. Повторна довіра до CA не потрібна (ключ CA поза кластером).
- Вузли: `k3d-dsogrowth-server-0` (taint control-plane) і `agent-0..2` у `zone-a/b/c`, усі `Ready`, k3s v1.35.5.
- Cilium 1.20.6, тест `scripts/test-netpol.sh`:
  ```
  без політик: open (очікувано open)
  default deny ingress+egress: blocked (очікувано blocked)
  egress клієнта дозволено, ingress сервера ще заборонено: blocked (очікувано blocked)
  явний дозвіл з обох боків: open (очікувано open)
  ```
- cert-manager v1.22.0, ClusterIssuer `rsmrtk-local-ca`, wildcard `*.rsmrtk-camp.online` (ECDSA, 90 днів, оновлення за 30).
- Envoy Gateway 1.10.1: Gateway `ingress/edge`, проксі 2 репліки, HPA 2–4, PDB `minAvailable 1`. Маршрути на HTTPS приймаються лише з namespace з міткою `gateway-access: "true"`.
- `scripts/test-ingress.sh` через системний DNS і системну довіру macOS:
  ```
  DNS: 127.0.0.1
  https://test.rsmrtk-camp.online/ -> 200
  http://test.rsmrtk-camp.online/ -> 301 https://test.rsmrtk-camp.online/
  issuer= /CN=DSOGrowth-001 Local Root CA/O=DSOGrowth-001
  ```
- `make check`: gitleaks без витоків, shellcheck, yamllint, kubeconform 18/18, дефолтних паролів немає.

## Зміни поза кластером (з дозволу)
- VM OrbStack: 16 → 24 ГіБ.
- `~/.config/dsogrowth/ca/root.{crt,key}`; корінь у login keychain з nameConstraints на `rsmrtk-camp.online`. Відкат: `make purge`.
- dnsmasq (brew) як процес користувача на `127.0.0.1:53535`; `/etc/resolver/rsmrtk-camp.online` (одноразово, sudo). Відкат: `make down`, `sudo rm /etc/resolver/rsmrtk-camp.online`.

## Не перевірено
- HSTS, заголовки безпеки, rate limit: етап 4 разом з маршрутами OpenMRS.
- Платформа ставиться Helm-скриптом; перехід під Argo CD на етапі 2.
- Реальне використання пам'яті під навантаженням.

## Відомі прогалини
- Ключ CA лежить файлом на Mac, а не в менеджері секретів (імітація; ADR-0003). Перенесення в OpenBao на етапі 2.
- Тестові образи `nginx-unprivileged`, `busybox` за тегом, не за digest; Kyverno (етап 2) вимагатиме digest, тести треба буде закріпити.
- Уроки: порт 5353 зайнятий mDNS, macOS-резолвер на ньому unicast не питає; `openssl s_client` (LibreSSL) завершується з ненульовим кодом і валить pipeline з `pipefail`.
