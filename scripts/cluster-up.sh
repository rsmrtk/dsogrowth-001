#!/usr/bin/env bash
# Піднімає k3d-кластер і ставить Cilium. Ідемпотентний: існуючий кластер не перестворює.
set -euo pipefail

CLUSTER=dsogrowth
CTX="k3d-${CLUSTER}"
CILIUM_VERSION=1.20.6
ROOT="$(cd "$(dirname "$0")/.." && pwd)"

if ! k3d cluster list -o json | jq -e --arg n "$CLUSTER" '.[] | select(.name == $n)' >/dev/null; then
  k3d cluster create --config "$ROOT/cluster/k3d.yaml"
fi

# Cilium потребує спільно змонтований bpffs у кожному вузлі; k3d-вузли це контейнери, тож монтуємо в них
for node in $(docker ps --filter "label=k3d.cluster=${CLUSTER}" --format '{{.Names}}' | grep -E -- '-(server|agent)-'); do
  if ! docker exec "$node" sh -c 'mount | grep -q "/sys/fs/bpf type bpf"'; then
    docker exec "$node" mount bpffs /sys/fs/bpf -t bpf
  fi
  docker exec "$node" mount --make-shared /sys/fs/bpf
done

helm upgrade --install cilium cilium \
  --repo https://helm.cilium.io --version "$CILIUM_VERSION" \
  --kube-context "$CTX" --namespace kube-system \
  --values "$ROOT/cluster/cilium-values.yaml" --wait --timeout 10m

kubectl --context "$CTX" wait --for=condition=Ready nodes --all --timeout=300s
kubectl --context "$CTX" get nodes -L topology.kubernetes.io/zone
