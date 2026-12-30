# shellcheck shell=bash
set -euo pipefail

: "${catalog:?}" "${liveCatalog:?}" "${expectedLiveSkills:?}" "${alphaCf:?}" "${betaCf:?}" "${out:?}"
catalog_json="$catalog/catalog.json"

if [ ! -f "$catalog_json" ]; then
  echo "check-fragments catalog test: missing $catalog_json" >&2
  exit 1
fi

jq -e \
  --arg alpha_cf "$alphaCf" \
  --arg beta_cf "$betaCf" \
  '
  .version == 1
  and .skills.alpha.checkFragmentsPath == "check-fragments/alpha"
  and .skills.alpha.checkFragmentsStorePath == $alpha_cf
  and .skills.beta.checkFragmentsPath == "check-fragments/beta"
  and .skills.beta.checkFragmentsStorePath == $beta_cf
  and .skills["pref-alpha"].checkFragmentsPath == "check-fragments/pref-alpha"
  and .skills["pref-alpha"].checkFragmentsStorePath == $alpha_cf
  and (.skills.plain | has("checkFragmentsPath") | not)
  and (.skills.plain | has("checkFragmentsStorePath") | not)
  ' \
  "$catalog_json" >/dev/null

cmp -s "$catalog/check-fragments/alpha" "$alphaCf"
cmp -s "$catalog/check-fragments/beta" "$betaCf"
cmp -s "$catalog/check-fragments/pref-alpha" "$alphaCf"

if [ -e "$catalog/check-fragments/plain" ]; then
  echo "check-fragments catalog test: unexpected check-fragments/plain entry" >&2
  exit 1
fi

shopt -s nullglob
golang_model_tiers=("$liveCatalog"/skills/golang-*/model-tiers)
if [ "${#golang_model_tiers[@]}" -gt 0 ]; then
  echo "check-fragments catalog test: unexpected golang model-tiers directories in live catalog: ${golang_model_tiers[*]}" >&2
  exit 1
fi

for skill in $expectedLiveSkills; do
  target="$liveCatalog/check-fragments/$skill"
  if [ ! -L "$target" ] || [ ! -f "$target" ]; then
    echo "check-fragments catalog test: broken or missing live check-fragments symlink: $target" >&2
    exit 1
  fi
done

echo "ok" >"$out"
