# ADR-0013: спостережуваність і SLO

Статус: прийнято (2026-12-28, етап 7).

## Рішення
- kube-prometheus-stack 96.11.1 (Prometheus, Alertmanager, Grafana, kube-state-metrics, node-exporter), Loki 3.6 одним
  процесом, Alloy, blackbox exporter. Простір імен `monitoring`, Grafana на `grafana.rsmrtk-camp.online`, пароль з OpenBao.
- Логи: Alloy читає логи всіх подів через Kubernetes API (без hostPath) і пише в Loki, зберігання 7 днів.
- Метрики JVM OpenMRS: Java-агент OpenTelemetry в образі upstream (`OMRS_OTEL_ENABLED`) → OTLP у Alloy → remote write у
  Prometheus. Конвеєр повторює `monitoring/alloy/` з репозиторію OpenMRS. Трейси вимкнено, як і в upstream.
- SLI доступності: синтетична перевірка `/openmrs/health/alive` через Envoy з перевіркою TLS кожні 30 с.
  SLI латентності: гістограма Envoy `upstream_rq_time` для маршруту `/openmrs`.
- SLO (цілі, не заяви): доступність 99.5% / 30 днів, 95% запитів швидші за 1 с / 30 днів.
- Алерти burn-rate за multiwindow: page 14.4x (1h і 5m) та 6x (6h і 30m), ticket 1x (3d і 6h). Окремі алерти на
  застарілі бекапи, канарку DR, невдалий restore-тест, відсутність даних перевірки. Кожен має `runbook_url`.
- Сповіщення: Alertmanager → Telegram. Токен бота і chat id в OpenBao (`monitoring/telegram`, `make telegram`);
  конфіг збирає ESO. Поки токена немає, приймач порожній.

## Ціна
- Один інстанс кожного компонента, сховище на локальному диску: **імітація**. У хмарі Loki на S3, Prometheus з
  довгим зберіганням (Thanos/Mimir або керований), Alertmanager у кластері з 3 реплік.
- Синтетичний SLI бачить лише один шлях; реальні помилки користувачів видно в метриках Envoy, SLO на них за 5xx не
  будувався, бо трафіку користувачів на стенді немає.
- Простір імен `monitoring` виключено з `workload-hardening` (ADR-0012).
