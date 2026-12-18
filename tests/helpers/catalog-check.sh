# shellcheck shell=bash
set -euo pipefail

: "${catalog:?}" "${storeDir:?}" "${checkJq:?}" "${out:?}"
catalog_json="$catalog/catalog.json"
if [ ! -f "$catalog_json" ]; then
  echo "catalog check: missing $catalog_json" >&2
  exit 1
fi

missing=()
while IFS=$'\t' read -r name rel_path; do
  if [ ! -f "$catalog/$rel_path/SKILL.md" ]; then
    missing+=("$name")
  fi
done < <(jq -r --arg store_dir "$storeDir" -f "$checkJq" "$catalog_json")

if [ "${#missing[@]}" -gt 0 ]; then
  echo "catalog check: missing SKILL.md for skills: ${missing[*]}" >&2
  exit 1
fi

echo "ok" >"$out"
