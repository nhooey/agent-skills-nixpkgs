# Canonical mattpocock module: every skill in mattpocock/skills built via
# mkAllSkillsFlake, with the vendored-category contract. Imported by ./flake.nix
# (standalone `?dir=pkgs/mattpocock` use) and by ../default.nix (the root's
# plain `import` fold).
#
# Skills live under `skills/<category>/<skill>/SKILL.md` (engineering,
# productivity, misc, in-progress). mkAllSkillsFlake's discoverSkills recurses
# through grouping directories and treats any directory containing SKILL.md as
# a leaf. Several skills keep companion Markdown files beside SKILL.md
# (HTML-REPORT.md, DEEPENING.md, DESIGN-IT-TWICE.md, etc.), so `extraFiles`
# re-adds `*.md`.
#
# `source = { owner = "mattpocock"; }` namespaces every package key as
# `agent-skill-mattpocock-<name>`, keeping these from colliding with other
# vendored owners in the root package set. The installed skill name stays bare.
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
      owner = "mattpocock";
    };
    skillsDir = "${src}/skills";
    packagePrefix = "agent-skill-";
    extraFiles = [ "*.md" ];
  };

  skillsOnly = mapAttrs (_: filterAttrs (n: _: hasPrefix "agent-skill-" n)) base.packages;
in
base
// {
  vendoredSkills = skillsOnly;
  source.packages = skillsOnly;
}
