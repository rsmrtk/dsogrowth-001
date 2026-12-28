#!/usr/bin/env bash
# Базова платформа етапу 1: cert-manager з локальним CA і Envoy Gateway.
# Після появи Argo CD (етап 2) ці ж чарти і значення переходять під керування Argo.
set -euo pipefail
CTX=k3d-dsogrowth
K="kubectl --context $CTX"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
CA_DIR="${HOME}/.config/dsogrowth/ca"

helm upgrade --install cert-manager oci://quay.io/jetstack/charts/cert-manager --version v1.22.0 \
  --kube-context "$CTX" --namespace cert-manager --create-namespace \
  --values "$ROOT/platform/cert-manager/values.yaml" --wait --timeout 10m

# Секрет кореня CA береться з файлів поза Git; dry-run|apply робить крок ідемпотентним
$K -n cert-manager create secret tls root-ca \
  --cert="$CA_DIR/root.crt" --key="$CA_DIR/root.key" --dry-run=client -o yaml | $K apply -f - >/dev/null
$K apply -f "$ROOT/platform/cert-manager/issuer.yaml"

helm upgrade --install eg oci://docker.io/envoyproxy/gateway-helm --version 1.10.1 \
  --kube-context "$CTX" --namespace envoy-gateway-system --create-namespace \
  --values "$ROOT/platform/envoy-gateway/values.yaml" --wait --timeout 10m

$K apply -f "$ROOT/platform/envoy-gateway/gateway.yaml"
$K -n ingress wait --for=condition=Ready certificate/wildcard-rsmrtk-camp --timeout=120s
$K -n ingress wait --for=condition=Programmed gateway/edge --timeout=300s
