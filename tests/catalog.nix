# Pure-Nix verification of `packages.<system>.catalog`:
#   - `catalog.json` is valid JSON matching schema v1 (`version`, `catalog_url`, `rev`, `skills`, `families`)
#   - core families are present and non-empty
#   - every family list is sorted, unique, and references only keys in `skills`
#   - every skill entry has valid `path` and `storePath`, and `skills/<name>/SKILL.md` resolves
{
  pkgs,
  catalog,
}:
let
  inherit (pkgs) lib;

  catalogJsonPath = "${catalog}/catalog.json";
  manifest =
    assert lib.assertMsg (builtins.pathExists catalogJsonPath)
      "catalog check: missing ${catalogJsonPath}";
    builtins.fromJSON (builtins.unsafeDiscardStringContext (builtins.readFile catalogJsonPath));

  coreFamilies = [
    "base"
    "skill-collections"
    "skill-packaging"
    "nix-tooling"
    "claude-code-tools"
    "applications"
    "browser-extensions-and-game-mods"
    "configuration"
    "content"
  ];

  missingCoreFamilies = builtins.filter (
    f: !(manifest.families ? ${f}) || manifest.families.${f} == [ ]
  ) coreFamilies;

  unsortedOrDupFamilies = builtins.filter (
    f:
    let
      members = manifest.families.${f};
    in
    lib.unique (lib.sort builtins.lessThan members) != members
  ) (builtins.attrNames manifest.families);

  unknownFamilyMembers = lib.concatLists (
    lib.mapAttrsToList (
      f: members: map (m: "${f}:${m}") (builtins.filter (m: !(manifest.skills ? ${m})) members)
    ) manifest.families
  );

  invalidSkillPaths = builtins.filter (name: manifest.skills.${name}.path != "skills/${name}") (
    builtins.attrNames manifest.skills
  );

  invalidStorePaths = builtins.filter (
    name: !(lib.hasPrefix "${builtins.storeDir}/" manifest.skills.${name}.storePath)
  ) (builtins.attrNames manifest.skills);

  missingSkillMds = builtins.filter (
    name: !(builtins.pathExists "${catalog}/${manifest.skills.${name}.path}/SKILL.md")
  ) (builtins.attrNames manifest.skills);
in
assert lib.assertMsg (manifest.version == 1)
  "catalog check: expected version 1, got ${toString (manifest.version or null)}";
assert lib.assertMsg ((manifest.catalog_url or null) == "github:nhooey/agent-skills-nixpkgs")
  "catalog check: expected catalog_url github:nhooey/agent-skills-nixpkgs, got ${
    toString (manifest.catalog_url or null)
  }";
assert lib.assertMsg (
  manifest ? rev && (manifest.rev == null || (builtins.isString manifest.rev && manifest.rev != ""))
) "catalog check: expected rev key to be a non-empty string or null";
assert lib.assertMsg (
  builtins.isAttrs manifest.skills && manifest.skills != { }
) "catalog check: skills must be a non-empty attrset";
assert lib.assertMsg (
  builtins.isAttrs manifest.families && manifest.families != { }
) "catalog check: families must be a non-empty attrset";
assert lib.assertMsg (
  missingCoreFamilies == [ ]
) "catalog check: missing or empty core families: ${lib.concatStringsSep ", " missingCoreFamilies}";
assert lib.assertMsg (unsortedOrDupFamilies == [ ])
  "catalog check: unsorted or duplicate family lists: ${lib.concatStringsSep ", " unsortedOrDupFamilies}";
assert lib.assertMsg (unknownFamilyMembers == [ ])
  "catalog check: family members missing from skills: ${lib.concatStringsSep ", " unknownFamilyMembers}";
assert lib.assertMsg (
  invalidSkillPaths == [ ]
) "catalog check: unexpected skill paths: ${lib.concatStringsSep ", " invalidSkillPaths}";
assert lib.assertMsg (
  invalidStorePaths == [ ]
) "catalog check: non-store storePaths: ${lib.concatStringsSep ", " invalidStorePaths}";
assert lib.assertMsg (
  missingSkillMds == [ ]
) "catalog check: missing SKILL.md for skills: ${lib.concatStringsSep ", " missingSkillMds}";
pkgs.writeText "skills-catalog-test" "ok\n"
