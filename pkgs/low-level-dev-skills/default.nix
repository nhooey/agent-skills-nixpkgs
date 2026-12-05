# Canonical low-level-dev-skills module: the 12 Rust skills in
# mohitmishra786/low-level-dev-skills under `${src}/skills/rust`, built via
# mkAllSkillsFlake with the vendored-category contract. Imported by ./flake.nix
# (standalone `?dir=pkgs/low-level-dev-skills` use) and by ../default.nix (the
# root's plain `import` fold).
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
      owner = "mohitmishra786";
    };
    skillsDir = "${src}/skills/rust";
    packagePrefix = "agent-skill-";
  };

  skillsOnly = mapAttrs (_: filterAttrs (n: _: hasPrefix "agent-skill-" n)) base.packages;
in
base
// {
  vendoredSkills = skillsOnly;
  source.packages = skillsOnly;
}
