# ADR-0004: вхід через Gateway API (Envoy Gateway)

Статус: прийнято (2026-12-28). Перевірка: етап 1 (тестовий под з TLS), етап 4 (OpenMRS).

## Варіанти
- ingress-nginx: за README проєкту best-effort підтримка тривала до березня 2026, далі без релізів і фіксів безпеки. Відхилено.
- Envoy Gateway: Gateway API, rate limit, заголовки, Coraza WAF через dynamic module.
- Traefik з k3s: Gateway API є, але WAF лише через сторонні плагіни.

## Рішення
Envoy Gateway. Upstream-контейнер `gateway` (nginx, master під root, пише в `conf.d`) замінюється на HTTPRoute: `/openmrs/spa/` на frontend, `/openmrs` на backend, `/` редирект на `/openmrs/spa/home`. CSP, HSTS і інші заголовки з `gateway/default.conf.template` переносяться в політики Envoy. HPA і PDB ставляться на Envoy-проксі.

WAF (Coraza з OWASP CRS) окремий опційний крок: модуль має тег `0.6.0-dev` і потребує image volumes (Kubernetes 1.35+). Решту він не блокує.

## Ціна
Відходимо від upstream-топології: заголовки безпеки треба підтримувати самим при оновленні upstream.
