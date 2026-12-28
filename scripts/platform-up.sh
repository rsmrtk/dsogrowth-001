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
$K wait --for=condition=Ready clustersecretstore/openbao --timeout=120s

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
echo "OK: платформа піднята"
