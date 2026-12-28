# Runbook: OpenMRS повільний (OpenMRSLatencyBudgetBurn*)

SLI: частка запитів до backend через Envoy (маршрут `/openmrs`) довших за 1 с. SLO: 95% швидші за 1 с.
Дашборд "OpenMRS SLO": p50/p95/p99, класи відповідей. `k` означає `kubectl --context k3d-dsogrowth`.

1. Чи це один ендпоінт? Логи Envoy в Grafana Explore, Loki: `{namespace="envoy-gateway-system"} |= "/openmrs/ws"`.
2. JVM: дашборд "JVM" (heap, GC, потоки). Heap під стелею і часті GC: підняти `-Xmx` в
   `apps/openmrs/base/app/backend.yaml` разом з лімітом пам'яті, через PR.
3. CPU: `k -n openmrs top pod`. Ліміту CPU немає свідомо (ADR-0012); якщо вузол перевантажений, дивитись `k top nodes`.
4. БД: повільні запити.
   ```
   k -n openmrs exec <primary> -c mariadb -- sh -c 'mariadb -uroot -p"$MARIADB_ROOT_PASSWORD" -e "SHOW FULL PROCESSLIST"'
   ```
5. Пошук пацієнтів повільний після масового імпорту: індекс Lucene перебудовується у фоні, дочекатись.
