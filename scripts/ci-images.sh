#!/usr/bin/env bash
# Для кожного образу з images/images.txt: скан trivy (ворота), далі за PUBLISH=true дзеркало в GHCR з тим самим digest,
# SBOM (syft, SPDX) як атестація і підпис cosign keyless через OIDC GitHub Actions. Ключів у CI немає.
set -euo pipefail
REG="ghcr.io/rsmrtk/dsogrowth-001"
PUBLISH="${PUBLISH:-false}"
fail=0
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
    crane copy "$src" "$dst:$tag"
    got=$(crane digest "$dst:$tag")
    [ "$got" = "$digest" ] || { echo "::error::$name: digest у GHCR $got, очікувався $digest"; exit 1; }
    syft scan --quiet --platform linux/arm64 "registry:$dst@$digest" -o spdx-json=sbom.json
    cosign sign --yes "$dst@$digest"
    cosign attest --yes --type spdxjson --predicate sbom.json "$dst@$digest"
    echo "$dst:$tag@$digest підписано, SBOM додано"
  fi
  echo "::endgroup::"
done < images/images.txt
exit "$fail"
