# Runbook: OpenMRS недоступний (OpenMRSAvailabilityBudgetBurn*)

Алерт рахує частку невдалих синтетичних перевірок `GET https://openmrs.rsmrtk-camp.online/openmrs/health/alive`
(blackbox через Envoy, TLS, маршрут, backend). SLO 99.5% за 30 днів. Дашборд: Grafana, "OpenMRS SLO".

Усі команди з `--context k3d-dsogrowth`, далі скорочено як `k`.

## 1. Де ламається шлях (2 хв)
```
k -n monitoring port-forward svc/blackbox-prometheus-blackbox-exporter 9115 &
curl -s 'localhost:9115/probe?module=https_openmrs&target=https://<сервіс envoy>.envoy-gateway-system.svc/openmrs/health/alive&debug=true' | tail -30
```
- TLS-помилка: сертифікат `wildcard-rsmrtk-camp` (`k -n ingress get certificate`), cert-manager.
- 503 від Envoy без upstream: backend не готовий, крок 2.
- 404: маршрут (`k -n openmrs get httproute openmrs -o yaml`, статус `Accepted`/`ResolvedRefs`).

## 2. Backend
```
k -n openmrs get pods -l app.kubernetes.io/name=openmrs-backend
k -n openmrs logs deploy/backend --tail=200
k -n openmrs get events --sort-by=.lastTimestamp | tail -20
```
- `CrashLoopBackOff` або `OOMKilled`: ліміт пам'яті 3Gi, `-Xmx2g`. Дивитись `lastState`.
- Startup триває (стартова проба до 60 хв): після оновлення схеми це нормально, дивитись лог Liquibase.
- `Communications link failure`: крок 3.
- Відмова admission (`verify-signatures`, `trusted-registry`): образ не з дзеркала або не підписаний, див. ADR-0012.

## 3. База даних
```
k -n openmrs get mariadb openmrs-db
k -n openmrs get mariadb openmrs-db -o jsonpath='{.status.currentPrimary}'
k -n openmrs get pods -l app.kubernetes.io/name=mariadb
```
Primary недоступний і failover не відбувся: оператор `k -n mariadb-operator logs deploy/mariadb-operator`.
Дані пошкоджено: [restore.md](restore.md).

## 4. Відкат
Якщо збій почався після зміни в Git: `git revert <коміт>`, push, синхронізація `openmrs-prod` в Argo CD,
перевірити, що `status.sync.revision` дорівнює SHA revert-коміту.

## Після інциденту
Постмортем, якщо згоріло понад 20% місячного бюджету (≈1.5 год недоступності).
