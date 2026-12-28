# Звіт етапу 7: спостережуваність і SLO

Дата: 2026-12-28. Коміти: `502090b`, `229b198`, `b47285d`. Рішення: [ADR-0013](../adr/0013-observability.md).

## Що піднято (простір імен `monitoring`)
| Компонент | Чарт | Призначення |
|---|---|---|
| kube-prometheus-stack | 96.11.1 | Prometheus (7 днів, 10 ГіБ), Alertmanager, Grafana, kube-state-metrics, node-exporter |
| Loki (один процес) | 7.8.0 | логи 7 днів |
| Alloy | 1.17.0 | логи подів через API → Loki; OTLP від backend → Prometheus remote write |
| blackbox exporter | 13.0.0 | синтетична перевірка `https://…/openmrs/health/alive` через Envoy з перевіркою TLS |

Дашборди Grafana: "OpenMRS SLO" (доступність за 30 днів, залишок бюджету, burn rate, латентність p50/p95/p99, класи відповідей) і "JVM Runtime" (з `monitoring/` репозиторію OpenMRS). Grafana: https://grafana.rsmrtk-camp.online, пароль з OpenBao.

## SLO і алерти
| SLI | SLO (ціль) | Алерти |
|---|---|---|
| Частка успішних синтетичних перевірок | 99.5% / 30 днів | page 14.4x (1h і 5m), page 6x (6h і 30m), ticket 1x (3d і 6h) |
| Частка запитів до backend швидших за 1 с (гістограма Envoy) | 95% / 30 днів | page 14.4x, ticket 6x |

Окремо: немає даних перевірки, застарілий повний бекап MariaDB, канарка DR, невдалий restore-тест, застарілий бекап Velero. Runbook на кожен: [docs/runbooks](../runbooks).

## Перевірки з виводом
Метрики і правила на даних (Prometheus API):
```
probe_success{service="openmrs"} = 1, probe_http_status_code = 200
openmrs:availability_errors:ratio_rate5m = 0, ratio_rate1h = 0
openmrs:latency_slow:ratio_rate5m = 0, ratio_rate1h = 0
jvm_memory_used_bytes, jvm_thread_count, jvm_class_count: job="openmrs-backend" (OTLP через Alloy)
velero_backup_last_successful_timestamp: 1 серія; kube_cronjob_status_last_successful_time{cronjob="dr-canary"}: є
```
Grafana: сторінка входу 200; дашборди "OpenMRS SLO" і "JVM Runtime" знайдено через API; джерела Prometheus, Loki, Alertmanager.

Алерт на штучний збій (`make test-alert`, backend зменшено до 0):
```
15:49:42 збій: backend зменшено до 0
алерт: OpenMRSAvailabilityBudgetBurnFast severity=page receivers=blackhole runbook=https://github.com/rsmrtk/dsogrowth-001/blob/main/docs/runbooks/openmrs-availability.md
15:52:42 алерт активний в Alertmanager через 180s після збою
15:53:33 backend знову Ready через 231s від початку збою
OK: алерт спрацював на штучний збій
```
Алерт також спрацював на справжній простій до тесту: rollout backend з новими змінними OTEL (Recreate, одна репліка) дав ~4 хв недоступності, і fast burn-rate алерт спалахнув. Тест через це спершу впав з "алерт уже активний"; тепер він чекає, поки старий алерт згасне.

## Не перевірено
- Доставка сповіщень у Telegram: бота немає, приймач `blackhole` (маршрутизація перевірена: алерт дійшов до Alertmanager з правильним приймачем).
- Алерти латентності, бекапів, канарки, restore-тесту на штучному збої (виразу перевірено наявність даних, спрацювання ні).
- Повнота логів у Loki під навантаженням.

## Відомі прогалини
- Кожен rollout backend спалює ~0.1% місячного бюджету доступності (≈4 хв з 216 хв на 30 днів).
- Синтетична перевірка з одного місця (з кластера), реальний шлях користувача (DNS, Mac) не перевіряється.
- Моніторинг поза Kyverno і перевіркою підписів; чарти upstream з тегами образів.
- Сховище метрик і логів на диску вузла, 7 днів.
