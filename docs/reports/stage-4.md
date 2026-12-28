# Звіт етапу 4: застосунок

Дата: 2026-12-28. Коміти: `d352f8f`, `7b4535a`, `72699ae`.

## Що піднято
| Компонент | Образ (дзеркало GHCR, за digest) | Репліки |
|---|---|---|
| backend OpenMRS 3.9.x | `openmrs-backend:3.9.x@sha256:f003b90e…` | 1 (стан у RWO-томі `/openmrs/data`, ADR-0009) |
| frontend (SPA, nginx) | `openmrs-frontend:3.9.x@sha256:14e27a1f…` | 2-4, HPA, PDB, topology spread по зонах |

Окремого gateway-контейнера з compose upstream немає: його роль (маршрутизація `/openmrs/spa/` на frontend, решти `/openmrs` на backend, редиректи) виконує HTTPRoute в Envoy Gateway, разом із заголовками безпеки (HSTS, CSP, X-Frame-Options, nosniff, Referrer-Policy).

Backend: БД через TLS `sslMode=verify-full` до сервісу primary, пароль admin генерується в OpenBao (дефолтний `Admin123` не працює), веб-адмінка модулів вимкнена, root FS лише для читання (записувані теки Tomcat і `/openmrs` копіює init-контейнер у emptyDir). Демо-дані: `make up` вмикає 50 демо-пацієнтів OpenMRS, якщо пацієнтів у БД ще немає (`scripts/app-seed.sh`).

## Перевірки з виводом
REST (`make test-app`, частина 1, `scripts/test-app.sh`):
```
корінь: 301 -> https://openmrs.rsmrtk-camp.online/openmrs/spa/home
SPA: 200, HSTS: 1
вхід admin з паролем з OpenBao: authenticated=true
вхід admin з дефолтним паролем upstream: authenticated=false
створено синтетичного пацієнта: OpenMRS ID 100050T
пошук за прізвищем: знайдено 1
пацієнтів у БД: 151
```
UI в браузері (Playwright, `make test-app`, частина 2, `scripts/test-ui.sh`):
```
вхід в UI: OK
реєстрація в UI: OK, Synthetic Uitest1798471322586
пошук в UI за "Uitest1798471322586": знайдено
```
Знімки: ![головна](img/01-home.png) ![картка пацієнта](img/03-chart.png) ![пошук](img/04-search.png)

## Не перевірено
- Робота в UI інших модулів (стаціонар, лабораторія, склад); перевірено лише вхід, реєстрацію і пошук.
- Поведінка під навантаженням, HPA frontend на реальному трафіку (лише налаштовано).
- Оновлення OpenMRS на нову версію з міграцією схеми.

## Відомі прогалини
- Backend одна репліка: кожен rollout (стратегія Recreate) дає 3-5 хв простою, і це помітно в SLO (етап 7: алерт спалахнув саме від такого rollout).
- Образ backend upstream має CRITICAL CVE у Spring 5.3 і Tomcat 9 з тимчасовими винятками до 2027-01/03 (ADR-0012).
- Playwright у тесті UI використовує локально закешований chromium headless shell; на чистій машині потрібне `npx playwright install chromium`.

## Пастки цього етапу
- Образ backend у стилі OpenShift: `tini` виконуваний лише групою 0, тож `runAsGroup: 0` і `fsGroup: 0`.
- Модулі OpenMRS створюють тригери: з увімкненим binlog MariaDB потрібне `log_bin_trust_function_creators=1`, інакше Liquibase падає з вимогою SUPER.
- SPA важить ~325 МБ: emptyDir з `sizeLimit: 256Mi` призводив до евікції подів frontend.
- REST `patient?q=` не повертає всіх пацієнтів (мінімальна довжина запиту): кількість рахується в БД.
