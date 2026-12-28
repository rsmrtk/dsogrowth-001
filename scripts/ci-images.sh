#!/usr/bin/env bash
# Для кожного образу з images/images.txt: скан trivy (ворота), далі за PUBLISH=true дзеркало в GHCR з тим самим digest,
# SBOM (syft, SPDX) як атестація і підпис cosign keyless через OIDC GitHub Actions. Ключів у CI немає.
set -euo pipefail
REG="ghcr.io/rsmrtk/dsogrowth-001"
PUBLISH="${PUBLISH:-false}"
fail=0
# GHCR відмовляє (DENIED) у перших секундах після створення нового пакета: повтор з паузою
copy() { local i; for i in 1 2 3; do crane copy "$1" "$2" && return 0; echo "повтор $i: $2"; sleep 20; done; return 1; }
while read -r name src; do
  [[ -z "${name:-}" || "$name" == \#* ]] && continue
  digest=${src##*@}; ref=${src%@*}; tag=${ref##*:}
  echo "::group::$name ($tag)"
  # Ворота: критичні вразливості з наявним виправленням, крім прийнятих у security/trivyignore.yaml
  if ! trivy image --quiet --platform linux/arm64 --severity CRITICAL --ignore-unfixed \
      --ignorefile security/trivyignore.yaml --exit-code 1 "$src"; then
    echo "::error::$name: критичні вразливості, образ не дзеркалиться"; fail=1; echo "::endgroup::"; continue
  fi
  if [ "$PUBLISH" = true ]; then
    dst="$REG/$name"
    copy "$src" "$dst:$tag"
    got=$(crane digest "$dst:$tag")
    [ "$got" = "$digest" ] || { echo "::error::$name: digest у GHCR $got, очікувався $digest"; exit 1; }
    syft scan --quiet --platform linux/arm64 "registry:$dst@$digest" -o spdx-json=sbom.json
    cosign sign --yes "$dst@$digest"
    cosign attest --yes --type spdxjson --predicate sbom.json "$dst@$digest"
    echo "$dst:$tag@$digest підписано, SBOM додано"
  fi
  echo "::endgroup::"
done < images/images.txt

# Свідомо НЕпідписаний образ у тому ж реєстрі: на ньому тест перевіряє, що Kyverno відхиляє непідписане (scripts/test-supply-chain.sh)
if [ "$PUBLISH" = true ]; then
  copy docker.io/library/busybox:1.37@sha256:5b0da975d434fb4475a57a353c505122dffbe8b066b7414a3a4391e20bc41028 "$REG/policy-test-unsigned:1.37"
fi
exit "$fail"
