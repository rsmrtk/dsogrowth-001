#!/usr/bin/env bash
# Видаляє лише кластер dsogrowth. Інші k3d/kind-кластери не чіпає.
set -euo pipefail

CLUSTER=dsogrowth
if k3d cluster list -o json | jq -e --arg n "$CLUSTER" '.[] | select(.name == $n)' >/dev/null; then
  k3d cluster delete "$CLUSTER"
else
  echo "Кластера ${CLUSTER} немає, нічого видаляти"
fi
