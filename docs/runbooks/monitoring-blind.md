# Runbook: немає даних синтетичної перевірки (OpenMRSSyntheticProbeMissing)

Без `probe_success` алерти доступності не спрацюють навіть при повній відмові. `k` означає `kubectl --context k3d-dsogrowth`.

1. `k -n monitoring get pods` — blackbox, Prometheus, оператор Running.
2. `k -n monitoring get probe openmrs -o yaml` — ціль містить актуальне ім'я сервісу Envoy
   (`k -n envoy-gateway-system get svc -l gateway.envoyproxy.io/owning-gateway-name=edge`). Після перестворення шлюзу
   ім'я змінюється: перезапустити `scripts/platform-up.sh` (він підставляє ім'я).
3. Prometheus UI → Status → Targets, ціль `probe/monitoring/openmrs`.
