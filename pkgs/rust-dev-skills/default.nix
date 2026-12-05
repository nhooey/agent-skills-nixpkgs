# Canonical rust-dev-skills module: every skill in saizul/rust-dev-skills built
# via mkAllSkillsFlake, with the vendored-category contract. Imported by
# ./flake.nix (standalone `?dir=pkgs/rust-dev-skills` use) and by ../default.nix
# (the root's plain `import` fold).
#
# Contributes 9 individual `agent-skill-saizul-*` skills under `${src}/skills`.
# `rust-lint-ci` and `rust-dependency-audit` also ship an `assets/` directory
# beside `references/` and `scripts/`, so `extraDirs` re-adds it.
{
  nixpkgs,
  agent-skills-nix,
  src,
}:
let
  inherit (nixpkgs.lib) filterAttrs hasPrefix mapAttrs;

  base = agent-skills-nix.lib.mkAllSkillsFlake {
    inherit nixpkgs;
    source = {
      owner = "saizul";
    };
    skillsDir = "${src}/skills";
    packagePrefix = "agent-skill-";
    extraDirs = [ "assets" ];
  };

  skillsOnly = mapAttrs (_: filterAttrs (n: _: hasPrefix "agent-skill-" n)) base.packages;
in
base
// {
  vendoredSkills = skillsOnly;
  source.packages = skillsOnly;
}
