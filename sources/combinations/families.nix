# One combination per repository family, plus the `base` combination every
# family includes. A repository's skills dev shell takes its family's
# combination as its one source and adds a source of its own only for a
# language or tool the rest of its family doesn't use (e.g. the Clojure
# skills in a Clojure repository, `python-hygiene-functional-style` in a
# Python-first one outside the skill families).
#
# The families are those of the cross-repository plan:
#
#   base                              5 high-signal local workflow routers
#   skill-collections                 base + skill authoring + Python style
#   skill-packaging                   skill-collections (nix-flakes covers input bumping)
#   nix-tooling                       base + design hygiene + changelogs + refactoring
#   claude-code-tools                 base + design hygiene + changelogs + refactoring
#                                     + strict and functional TypeScript
#   applications                      base + design hygiene + changelogs + refactoring
#   browser-extensions-and-game-mods  base + design hygiene
#   configuration                     base + GitHub repo policies
#   content                           base
#
# Every first-party pick is a list of skill names, so a combination holds
# exactly the skills named here: a new skill in a collection joins a family
# only when it is added below, and a name a collection no longer has is an
# evaluation error. Generic textbook vendored sets (humanizer, skill-creator,
# superpowers) stay available as opt-in packages and in `authoring.nix`, not in
# default family combinations. Families splice `base` (or another family) in as
# a source, so each shared set is defined once.
#
# `skillSources` holds the category-2 repos by input name and
# `vendoredSources` the category-1 sources by pkgs/ directory name.
itemArgs@{
  nixpkgs,
  agent-skills-nix,
  systems,
  skillSources,
  vendoredSources,
  ...
}:
let
  inherit (nixpkgs) lib;

  mk =
    name: sources:
    agent-skills-nix.lib.mkCombination {
      inherit nixpkgs systems sources;
      name = "agent-skills-nixpkgs-${name}";
      envName = "agent-skills-${name}";
      packagePrefix = "agent-skill-";
    };

  pick = repo: skills: {
    source = skillSources.${repo};
    inherit skills;
  };

  base = mk "base" [
    (pick "coding-agent-skills" [
      "coding-agent-workflows"
    ])
    (pick "git-skills" [
      "git-hygiene-and-workflows"
      "github-pull-requests"
    ])
    (pick "nix-skills" [
      "nix-flakes"
    ])
    (pick "software-design-skills" [
      "software-design-declarative-plan-graph"
    ])
  ];

  designHygiene = pick "software-design-skills" [
    "design-hygiene"
  ];

  changelogs = {
    source = vendoredSources."update-changelog";
  };

  refactoring = (import ./refactoring.nix itemArgs).combinations.refactoring;

  skillCollections = mk "skill-collections" [
    { source = base; }
    (pick "python-skills" [
      "python-hygiene-functional-style"
    ])
    (pick "skill-authoring-skills" [
      "skill-authoring"
    ])
  ];

  families = {
    inherit base;
    skill-collections = skillCollections;
    skill-packaging = mk "skill-packaging" [
      { source = skillCollections; }
    ];
    nix-tooling = mk "nix-tooling" [
      { source = base; }
      designHygiene
      changelogs
      { source = refactoring; }
    ];
    claude-code-tools = mk "claude-code-tools" [
      { source = base; }
      designHygiene
      changelogs
      { source = refactoring; }
      { source = vendoredSources."typescript-strict"; }
      (pick "typescript-skills" [
        "typescript-hygiene-functional-style"
      ])
    ];
    applications = mk "applications" [
      { source = base; }
      designHygiene
      changelogs
      { source = refactoring; }
    ];
    browser-extensions-and-game-mods = mk "browser-extensions-and-game-mods" [
      { source = base; }
      designHygiene
    ];
    configuration = mk "configuration" [
      { source = base; }
      (pick "git-skills" [
        "github-repo-policies"
      ])
    ];
    content = mk "content" [
      { source = base; }
    ];
  };
in
{
  reconcileScriptFor =
    system: lib.concatStringsSep "\n" (lib.mapAttrsToList (_: c: c.reconcileScript system) families);
  combinations = families;
}
