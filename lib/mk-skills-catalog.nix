# Builds the pre-built skill catalog derivation (`packages.<system>.catalog`)
# using native Nix primitives (`pkgs.formats.json` + `pkgs.linkFarm`):
#
#   $out/catalog.json              v1 manifest (`version`, `catalog_url`, `rev`, `skills`, `families`)
#   $out/skills/<skill-name>       symlink to each skill's store directory
#   $out/check-fragments/<name>    symlink to each skill's `passthru.checkFragments` (when present)
#
# Home Manager installs this single derivation at
# `$XDG_DATA_HOME/agent-skills-catalog` so direnv can reconcile repo
# `.agents/skills/` symlinks with zero Nix evaluations.
{
  pkgs,
  skillPackages,
  combinations,
  system,
  name ? "agent-skills-catalog",
  catalogUrl ? "github:nhooey/agent-skills-nixpkgs",
  rev ? null,
}:
let
  inherit (pkgs) lib;

  # Individual skill derivations exported in `packages.<system>`.
  individualSkills = lib.filterAttrs (
    pkgKey: drv: lib.hasPrefix "agent-skill-" pkgKey && (drv.passthru.isFlakeSkill or false)
  ) skillPackages;

  # Count how many packages claim each bare `flakeSkillName` so collisions
  # across upstream owners are disambiguated by `<owner>-<name>`.
  skillNameCounts = lib.foldl' (
    acc: drv:
    let
      sn = drv.passthru.flakeSkillName;
    in
    acc // { ${sn} = (acc.${sn} or 0) + 1; }
  ) { } (builtins.attrValues individualSkills);

  mkEntry = drv: rec {
    inherit drv;
    drvSkillName = drv.passthru.flakeSkillName;
    skillDir = "${drv}/share/agent-skills/${drvSkillName}";
    checkFragments = drv.passthru.checkFragments or null;
  };

  individualCatalogSkills = lib.mapAttrs' (
    pkgKey: drv:
    let
      sn = drv.passthru.flakeSkillName;
      catalogName = if skillNameCounts.${sn} > 1 then lib.removePrefix "agent-skill-" pkgKey else sn;
    in
    lib.nameValuePair catalogName (mkEntry drv)
  ) individualSkills;

  # Skills contributed by combinations (including prefixed entries such as
  # `trailofbits-*`, `anthropic-skill-creator`, and `superpowers-*`).
  combinationCatalogSkills = lib.foldl' (
    acc: combination:
    let
      combEntries = lib.mapAttrs' (
        _: drv: lib.nameValuePair drv.passthru.flakeSkillName (mkEntry drv)
      ) combination.packages.${system};
    in
    acc // combEntries
  ) { } (builtins.attrValues combinations);

  catalogSkills = individualCatalogSkills // combinationCatalogSkills;

  checkFragmentsBySkill = lib.mapAttrs (_: entry: entry.checkFragments) (
    lib.filterAttrs (_: entry: entry.checkFragments != null) catalogSkills
  );

  families = lib.mapAttrs (
    _: combination:
    lib.sort builtins.lessThan (
      lib.mapAttrsToList (_: drv: drv.passthru.flakeSkillName) combination.packages.${system}
    )
  ) combinations;

  manifest = {
    version = 1;
    catalog_url = catalogUrl;
    inherit rev;
    skills = lib.mapAttrs (
      skillName: entry:
      {
        path = "skills/${skillName}";
        storePath = entry.skillDir;
      }
      // lib.optionalAttrs (entry.checkFragments != null) {
        checkFragmentsPath = "check-fragments/${skillName}";
        checkFragmentsStorePath = "${entry.checkFragments}";
      }
    ) catalogSkills;
    inherit families;
  };

  catalogJson = (pkgs.formats.json { }).generate "catalog.json" manifest;

  linkEntries = [
    {
      name = "catalog.json";
      path = catalogJson;
    }
  ]
  ++ lib.mapAttrsToList (skillName: entry: {
    name = "skills/${skillName}";
    path = entry.skillDir;
  }) catalogSkills
  ++ lib.mapAttrsToList (skillName: checkFragments: {
    name = "check-fragments/${skillName}";
    path = "${checkFragments}";
  }) checkFragmentsBySkill;
in
(pkgs.linkFarm name linkEntries).overrideAttrs (old: {
  passthru = (old.passthru or { }) // {
    inherit checkFragmentsBySkill;
  };
})
