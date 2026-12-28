#!/usr/bin/env bash
# Етап 6: Kyverno пропускає в просторі імен з images.dsogrowth.io/verify=true лише підписані CI образи з дзеркала.
# Перевірка через admission у режимі server dry-run: поди не створюються.
set -euo pipefail
K="kubectl --context k3d-dsogrowth"
NS=supply-chain-test
REG=ghcr.io/rsmrtk/dsogrowth-001
trap '$K delete namespace $NS --ignore-not-found --wait=false >/dev/null' EXIT
$K apply -f - >/dev/null <<YAML
apiVersion: v1
kind: Namespace
metadata:
  name: $NS
  labels: { images.dsogrowth.io/verify: "true", pod-security.kubernetes.io/enforce: restricted }
YAML

pod() { # ім'я образ
  cat <<YAML
apiVersion: v1
kind: Pod
metadata: { name: $1, namespace: $NS }
spec:
  automountServiceAccountToken: false
  securityContext: { runAsNonRoot: true, runAsUser: 65534, seccompProfile: { type: RuntimeDefault } }
  containers:
    - name: c
      image: $2
      command: ["sleep", "60"]
      securityContext: { allowPrivilegeEscalation: false, readOnlyRootFilesystem: true, capabilities: { drop: [ALL] } }
      resources: { requests: { cpu: 10m, memory: 16Mi }, limits: { memory: 32Mi } }
YAML
}
fail=0
check() { # опис образ очікування(allow|текст відмови)
  local out rc=0
  out=$(pod t "$2" | $K apply --dry-run=server -f - 2>&1) || rc=$?
  if [ "$3" = allow ]; then
    if [ $rc = 0 ]; then echo "OK    $1: пропущено"; else echo "FAIL  $1: відхилено: $out"; fail=1; fi
  elif [ $rc != 0 ] && grep -q "$3" <<<"$out"; then echo "OK    $1: відхилено ($3)"
  else echo "FAIL  $1: очікувалась відмова '$3', отримано rc=$rc: $out"; fail=1; fi
}
check "образ з Docker Hub напряму" "docker.io/library/busybox:1.37@sha256:5b0da975d434fb4475a57a353c505122dffbe8b066b7414a3a4391e20bc41028" "дозволені лише образи з ghcr.io/rsmrtk/dsogrowth-001/"
check "непідписаний образ у нашому реєстрі" "$REG/policy-test-unsigned:1.37@sha256:5b0da975d434fb4475a57a353c505122dffbe8b066b7414a3a4391e20bc41028" "не підписаний"
check "підписаний CI образ з дзеркала" "$REG/alpine-k8s:1.35.12@sha256:557fa9e0d361fb4cc79188fbce28c0dfcdbc94de7d01e2634f263d20ce5850ab" allow
[ $fail = 0 ] && echo "OK: ланцюг постачання перевіряється на admission" || exit 1
