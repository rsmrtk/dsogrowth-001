#!/usr/bin/env bash
# Статичні перевірки репо. Кожен крок валить скрипт; підсумок у кінці.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

echo "== gitleaks"
gitleaks dir . --no-banner --redact

echo "== shellcheck"
shellcheck scripts/*.sh

echo "== yamllint"
yamllint -s -d '{extends: default, rules: {line-length: {max: 160}, document-start: disable, truthy: {check-keys: false}, braces: {max-spaces-inside: 1}, brackets: {max-spaces-inside: 1}}}' cluster/ platform/ tests/ gitops/ apps/

echo "== образи в маніфестах збігаються з images/images.txt"
./scripts/sync-images.sh --check

echo "== kubeconform (схеми Kubernetes 1.35 + каталог CRD)"
find platform tests gitops -name '*.yaml' ! -name '*values.yaml' -print0 | xargs -0 kubeconform -strict -summary -kubernetes-version 1.35.0 \
  -schema-location default \
  -schema-location 'https://raw.githubusercontent.com/datreeio/CRDs-catalog/main/{{.Group}}/{{.ResourceKind}}_{{.ResourceAPIVersion}}.json'

echo "== зібрані overlays (kustomize build)"
mkdir -p "$ROOT/.build"
for o in apps/openmrs/overlays/*/; do
  [ -f "$o/kustomization.yaml" ] || continue
  name=$(basename "$o")
  kubectl kustomize "$o" >"$ROOT/.build/openmrs-$name.yaml"
  kubeconform -strict -summary -kubernetes-version 1.35.0 -schema-location default \
    -schema-location 'https://raw.githubusercontent.com/datreeio/CRDs-catalog/main/{{.Group}}/{{.ResourceKind}}_{{.ResourceAPIVersion}}.json' \
    "$ROOT/.build/openmrs-$name.yaml"
done

echo "== kube-linter і checkov (зібраний застосунок)"
kube-linter lint "$ROOT"/.build/openmrs-*.yaml
# Свідомо прийнято (ADR-0012): CKV_K8S_11 ліміт CPU (throttling гірший за спільний CPU), CKV_K8S_35 секрети в env
# (скрипти образів upstream читають лише env), CKV_K8S_40 uid нижче 10000 (фіксовані uid образів upstream)
checkov --quiet --compact --framework kubernetes --skip-check CKV_K8S_11,CKV_K8S_35,CKV_K8S_40 \
  -f "$ROOT"/.build/openmrs-*.yaml

echo "== дефолтні облікові дані upstream у маніфестах і зібраному YAML"
# Документація може їх називати; маніфести й значення чартів не можуть. Ім'я користувача openmrs не секрет, ловимо паролі
manifest_dirs=()
for d in cluster platform apps gitops .build; do [ -d "$d" ] && manifest_dirs+=("$d"); done
if grep -rInE 'Admin123|PASSWORD[^:=]*[:=][[:space:]]*"?openmrs"?' "${manifest_dirs[@]}"; then
  echo "FAIL: знайдено дефолтні облікові дані"; exit 1
fi

echo "OK: усі перевірки пройдено"
