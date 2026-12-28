#!/usr/bin/env bash
# Узгоджує маніфести з images/images.txt: кожне посилання ghcr.io/rsmrtk/dsogrowth-001/<ім'я>:тег@digest
# отримує тег і digest зі списку. З --check лише перевіряє і падає при розбіжності (make check, CI).
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
REG=ghcr.io/rsmrtk/dsogrowth-001
mode=${1:-fix}
bad=0
files=$(grep -rlE "$REG/" apps platform --include='*.yaml' || true)
while read -r name src; do
  [[ -z "${name:-}" || "$name" == \#* ]] && continue
  want="$REG/$name:${src#*:}"   # тег@digest з upstream-посилання
  for f in $files; do
    while read -r have; do
      [ "$have" = "$want" ] && continue
      if [ "$mode" = --check ]; then echo "розбіжність у $f: $have, у images.txt $want"; bad=1
      else sed -i.bak "s|$have|$want|g" "$f" && rm -f "$f.bak" && echo "оновлено $f: $want"; fi
    done < <(grep -oE "$REG/$name:[^@\" ]+@sha256:[a-f0-9]{64}" "$f" | sort -u)
  done
done < images/images.txt
exit "$bad"
