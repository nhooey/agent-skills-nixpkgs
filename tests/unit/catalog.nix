# Build-time verification of `packages.<system>.catalog` (zero evaluation-time IFD):
#   - `catalog.json` is valid JSON matching schema v1 (`version`, `catalog_url`, `rev`, `skills`, `families`)
#   - core families are present and non-empty
#   - every family list is sorted, unique, and references only keys in `skills`
#   - every skill entry has valid `path` and `storePath`, and `skills/<name>/SKILL.md` resolves
{
  pkgs,
  catalog,
}:
pkgs.runCommand "skills-catalog-test" {
  inherit catalog;
  storeDir = builtins.storeDir;
  checkJq = ../helpers/catalog-check.jq;
  nativeBuildInputs = [ pkgs.jq ];
} (builtins.readFile ../helpers/catalog-check.sh)
