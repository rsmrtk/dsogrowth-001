#!/usr/bin/env bash
# Доводить, що CNI справді виконує NetworkPolicy: доступ є -> default deny -> доступу немає -> явний дозвіл -> доступ є.
# Створює і прибирає лише свій namespace netpol-test.
set -euo pipefail
K="kubectl --context k3d-dsogrowth -n netpol-test"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"

cleanup() { kubectl --context k3d-dsogrowth delete namespace netpol-test --ignore-not-found --wait=false >/dev/null; }
trap cleanup EXIT

# Попередній прогін міг лишити namespace у стані Terminating
kubectl --context k3d-dsogrowth wait --for=delete namespace/netpol-test --timeout=120s 2>/dev/null || true

kubectl --context k3d-dsogrowth apply -f "$ROOT/tests/netpol/base.yaml" >/dev/null
$K wait --for=condition=Ready pod/server pod/client --timeout=180s >/dev/null

probe() { $K exec client -- wget -q -T 3 -O /dev/null http://server:8080/ 2>/dev/null && echo open || echo blocked; }

expect() {
  local want=$1 got
  got=$(probe)
  echo "$2: $got (очікувано $want)"
  [ "$got" = "$want" ]
}

expect open "без політик"
$K apply -f "$ROOT/tests/netpol/deny-all.yaml" >/dev/null
sleep 3
expect blocked "default deny ingress+egress"
$K apply -f "$ROOT/tests/netpol/allow-client-egress.yaml" >/dev/null
sleep 3
expect blocked "egress клієнта дозволено, ingress сервера ще заборонено"
$K apply -f "$ROOT/tests/netpol/allow-server-ingress.yaml" >/dev/null
sleep 3
expect open "явний дозвіл з обох боків"
echo "OK: NetworkPolicy виконується"
