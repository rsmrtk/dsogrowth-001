#!/usr/bin/env bash
# Платформа: cert-manager, OpenBao + ESO, Envoy Gateway, Kyverno, Argo CD.
# Порядок важливий: root-ca для вхідного сертифіката тепер іде з OpenBao через ESO.
# Самі оператори ставляться Helm-ом зі скрипта (бутстрап); те, що поверх них, веде Argo CD з Git.
set -euo pipefail
CTX=k3d-dsogrowth
K="kubectl --context $CTX"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SEAL_KEY="${HOME}/.config/dsogrowth/bao/seal.key"
HELM="helm upgrade --install --kube-context $CTX"
TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT

$HELM cert-manager oci://quay.io/jetstack/charts/cert-manager --version v1.22.0 \
  --namespace cert-manager --create-namespace \
  --values "$ROOT/platform/cert-manager/values.yaml" --wait --timeout 10m
$K apply -f "$ROOT/platform/namespaces.yaml"
$K apply -f "$ROOT/platform/cert-manager/internal-ca.yaml"
$K wait --for=condition=Ready clusterissuer/cluster-internal-ca --timeout=120s

# OpenBao. Ключ static seal створюється один раз на Mac (імітація KMS) і передається Secret-ом
(umask 077; mkdir -p "$(dirname "$SEAL_KEY")"; [ -s "$SEAL_KEY" ] || openssl rand -out "$SEAL_KEY" 32)
$K -n openbao create secret generic openbao-seal --from-file=key="$SEAL_KEY" \
  --dry-run=client -o yaml | $K apply -f - >/dev/null
$K apply -f "$ROOT/platform/openbao/tls.yaml"
$K -n openbao wait --for=condition=Ready certificate/openbao-tls --timeout=120s
# Без --wait: под не стає Ready, доки OpenBao не ініціалізовано
$HELM openbao oci://ghcr.io/openbao/charts/openbao --version 0.30.9 \
  --namespace openbao --values "$ROOT/platform/openbao/values.yaml"
until $K -n openbao get pod openbao-0 >/dev/null 2>&1; do sleep 2; done
$K -n openbao wait --for=jsonpath='{.status.phase}'=Running pod/openbao-0 --timeout=300s
"$ROOT/scripts/bao-bootstrap.sh"
$K -n openbao wait --for=condition=Ready pod/openbao-0 --timeout=120s

$HELM external-secrets external-secrets --repo https://charts.external-secrets.io --version 3.0.0 \
  --namespace external-secrets --values "$ROOT/platform/external-secrets/values.yaml" --wait --timeout 10m
$K apply -f "$ROOT/platform/external-secrets/store.yaml"
$K wait --for=condition=Ready clustersecretstore --all --timeout=120s

# Garage: S3 для бекапів. Секрети з OpenBao, потім layout, бакети і ключі через admin API
$K apply -f "$ROOT/platform/garage/garage.yaml"
until $K -n garage get pod garage-0 >/dev/null 2>&1; do sleep 2; done
# /health дає 503 до першого layout, тож Ready можливий лише після бутстрапу
$K -n garage wait --for=jsonpath='{.status.phase}'=Running pod/garage-0 --timeout=300s
"$ROOT/scripts/garage-bootstrap.sh"
$K -n garage wait --for=condition=Ready pod/garage-0 --timeout=120s

$K apply -f "$ROOT/platform/cert-manager/root-ca-externalsecret.yaml"
$K -n cert-manager wait --for=condition=Ready externalsecret/root-ca --timeout=120s
$K apply -f "$ROOT/platform/cert-manager/issuer.yaml"

$HELM eg oci://docker.io/envoyproxy/gateway-helm --version 1.10.1 \
  --namespace envoy-gateway-system --create-namespace \
  --values "$ROOT/platform/envoy-gateway/values.yaml" --wait --timeout 10m
$K apply -f "$ROOT/platform/envoy-gateway/gateway.yaml"
$K -n ingress wait --for=condition=Ready certificate/wildcard-rsmrtk-camp --timeout=120s
$K -n ingress wait --for=condition=Programmed gateway/edge --timeout=300s

$HELM kyverno kyverno --repo https://kyverno.github.io/kyverno/ --version 3.10.0 \
  --namespace kyverno --values "$ROOT/platform/kyverno/values.yaml" --wait --timeout 10m

$HELM mariadb-operator-crds mariadb-operator-crds --repo https://helm.mariadb.com/mariadb-operator --version 26.10.2 \
  --namespace mariadb-operator --wait --timeout 5m
$HELM mariadb-operator mariadb-operator --repo https://helm.mariadb.com/mariadb-operator --version 26.10.2 \
  --namespace mariadb-operator --values "$ROOT/platform/mariadb-operator/values.yaml" --wait --timeout 10m

$HELM argocd argo-cd --repo https://argoproj.github.io/argo-helm --version 10.20.14 \
  --namespace argocd --values "$ROOT/platform/argocd/values.yaml" --wait --timeout 10m
$K apply -f "$ROOT/platform/argocd/externalsecret.yaml" -f "$ROOT/platform/argocd/route.yaml"
$K -n argocd wait --for=condition=Ready externalsecret/argocd-ops-account --timeout=120s
# AppProject лише зі скрипта: застосунки не можуть змінити межі власного проєкту
$K apply -f "$ROOT/gitops/projects/"
$K apply -f "$ROOT/gitops/bootstrap/root.yaml"
for app in root policies; do
  until $K -n argocd get application "$app" >/dev/null 2>&1; do sleep 3; done
  $K -n argocd wait --for=jsonpath='{.status.health.status}'=Healthy application/"$app" --timeout=300s
  $K -n argocd wait --for=jsonpath='{.status.sync.status}'=Synced application/"$app" --timeout=300s
done
# Моніторинг (ADR-0013): до Velero, щоб його ServiceMonitor мав CRD
$K apply -f "$ROOT/platform/monitoring/secrets.yaml"
$K -n monitoring wait --for=condition=Ready externalsecret --all --timeout=120s
$HELM kube-prometheus-stack kube-prometheus-stack --repo https://prometheus-community.github.io/helm-charts --version 96.11.1 \
  --namespace monitoring --values "$ROOT/platform/monitoring/kube-prometheus-stack-values.yaml" --wait --timeout 15m
$HELM loki loki --repo https://grafana.github.io/helm-charts --version 7.8.0 \
  --namespace monitoring --values "$ROOT/platform/monitoring/loki-values.yaml" --wait --timeout 10m
$HELM alloy alloy --repo https://grafana.github.io/helm-charts --version 1.17.0 \
  --namespace monitoring --values "$ROOT/platform/monitoring/alloy-values.yaml" --wait --timeout 10m
# Blackbox перевіряє TLS тим самим локальним кореневим CA, що й браузер
$K -n ingress get secret wildcard-rsmrtk-camp-tls -o jsonpath='{.data.ca\.crt}' | base64 -d >"$TMP/root-ca.crt"
$K -n monitoring create configmap blackbox-root-ca --from-file=ca.crt="$TMP/root-ca.crt" --dry-run=client -o yaml | $K apply -f -
$HELM blackbox prometheus-blackbox-exporter --repo https://prometheus-community.github.io/helm-charts --version 13.0.0 \
  --namespace monitoring --values "$ROOT/platform/monitoring/blackbox-values.yaml" --wait --timeout 5m
# Ім'я сервісу Envoy містить хеш шлюзу: беремо з кластера, а не з конвенції
envoy_svc=$($K -n envoy-gateway-system get svc -l gateway.envoyproxy.io/owning-gateway-name=edge -o jsonpath='{.items[0].metadata.name}')
sed "s/ENVOY_SERVICE/$envoy_svc/" "$ROOT/platform/monitoring/scrape.yaml" | $K apply -f -
$K apply -f "$ROOT/platform/monitoring/rules.yaml" -f "$ROOT/platform/monitoring/route.yaml"
for d in "$ROOT"/platform/monitoring/dashboards/*.json; do
  n=$(basename "$d" .json)
  $K -n monitoring create configmap "dashboard-$n" --from-file="$n.json=$d" --dry-run=client -o yaml \
    | $K label --local -f - grafana_dashboard=1 -o yaml | $K apply -f -
done

# Velero: секрети (S3 і пароль Kopia) мають бути до старту, CA для TLS до Garage передається значенням
$K apply -f "$ROOT/platform/velero/secrets.yaml"
$K -n velero wait --for=condition=Ready externalsecret --all --timeout=120s
garage_ca=$($K -n garage get secret garage-tls -o jsonpath='{.data.ca\.crt}')
$HELM velero velero --repo https://vmware-tanzu.github.io/helm-charts --version 12.2.6 \
  --namespace velero --values "$ROOT/platform/velero/values.yaml" \
  --set "configuration.backupStorageLocation[0].caCert=$garage_ca" --wait --timeout 10m
$K -n velero wait --for=jsonpath='{.status.phase}'=Available backupstoragelocation/default --timeout=120s
$K apply -f "$ROOT/platform/velero/schedule.yaml"

# prod синхронізується вручну; make up робить лише перший sync, якщо його ще не було
until $K -n argocd get application openmrs-prod >/dev/null 2>&1; do sleep 3; done
if [ -z "$($K -n argocd get application openmrs-prod -o jsonpath='{.status.operationState.phase}')" ]; then
  $K -n argocd patch application openmrs-prod --type merge \
    -p '{"operation":{"initiatedBy":{"username":"make-up"},"sync":{"revision":"main"}}}' >/dev/null
fi
$K -n argocd wait --for=jsonpath='{.status.operationState.phase}'=Succeeded application/openmrs-prod --timeout=2400s
$K -n openmrs wait --for=condition=Ready mariadb/openmrs-db --timeout=900s
$K -n openmrs rollout status deploy/backend --timeout=40m
"$ROOT/scripts/app-seed.sh"
# dev на вимогу: make up ENV=dev
if [ "${ENV:-prod}" = dev ]; then
  $K apply -f "$ROOT/gitops/optional/openmrs-dev.yaml"
  $K -n argocd wait --for=jsonpath='{.status.sync.status}'=Synced application/openmrs-dev --timeout=1800s
fi
echo "OK: платформа піднята"
