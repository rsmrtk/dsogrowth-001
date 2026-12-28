#!/usr/bin/env bash
# Перевірка admission: правильний под проходить, кожне порушення окремо відхиляється.
# Простір імен з PSA baseline, тож відмову дає саме Kyverno, а не PSA.
# Лише --dry-run=server: запит проходить вебхуки Kyverno, але в кластері нічого не створюється.
set -euo pipefail
K="kubectl --context k3d-dsogrowth"
NS=policy-test
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
IMG='nginxinc/nginx-unprivileged:1.29-alpine@sha256:0c79d56aee561a1d81c63f00eee5fb5fe29279560cdc55e91425133104c7fbe6'

$K apply -f "$ROOT/tests/policy/namespace.yaml" >/dev/null

good=$(jq -n --arg img "$IMG" '{
  apiVersion: "v1", kind: "Pod", metadata: {name: "policy-probe"},
  spec: {
    automountServiceAccountToken: false,
    securityContext: {runAsNonRoot: true, runAsUser: 101, seccompProfile: {type: "RuntimeDefault"}},
    containers: [{
      name: "c", image: $img,
      securityContext: {allowPrivilegeEscalation: false, readOnlyRootFilesystem: true, capabilities: {drop: ["ALL"]}},
      resources: {requests: {cpu: "10m", memory: "16Mi"}, limits: {memory: "64Mi"}}
    }]
  }}')

fail=0
# $1 опис, $2 jq-фільтр зіпсування, $3 очікування: allow|deny, $4 очікуваний фрагмент повідомлення
probe() {
  local out rc
  out=$(jq "$2" <<<"$good" | $K -n "$NS" apply --dry-run=server -f - 2>&1) && rc=0 || rc=$?
  if [ "$3" = allow ] && [ $rc -eq 0 ]; then
    echo "OK    $1: прийнято"
  elif [ "$3" = deny ] && [ $rc -ne 0 ] && grep -q "workload-hardening" <<<"$out" && grep -q "$4" <<<"$out"; then
    echo "OK    $1: відхилено Kyverno ($4)"
  else
    echo "FAIL  $1: rc=$rc, очікувано $3"; echo "$out" | head -3; fail=1
  fi
}

probe "правильний под" '.' allow ""
probe "тег latest без digest" '.spec.containers[0].image="nginx:latest"' deny "digest"
probe "без limits.memory" 'del(.spec.containers[0].resources.limits)' deny "limits.memory"
probe "runAsNonRoot: false" '.spec.securityContext.runAsNonRoot=false | .spec.securityContext.runAsUser=0' deny "runAsNonRoot"
probe "без readOnlyRootFilesystem" 'del(.spec.containers[0].securityContext.readOnlyRootFilesystem)' deny "readOnlyRootFilesystem"
probe "без drop ALL" 'del(.spec.containers[0].securityContext.capabilities)' deny "drop"
probe "Deployment з тегом (autogen)" '{apiVersion: "apps/v1", kind: "Deployment", metadata: {name: "policy-probe"},
  spec: {selector: {matchLabels: {app: "p"}}, template: {metadata: {labels: {app: "p"}}, spec: (.spec | .containers[0].image="nginx:1.29")}}}' deny "digest"

if [ $fail -ne 0 ]; then echo "FAIL: є відхилення від очікуваного"; exit 1; fi
echo "OK: політики admission працюють"
