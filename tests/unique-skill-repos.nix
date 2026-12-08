# Checks that flake.lock and sources/aggregated/flake.lock contain no
# duplicate skill repository nodes, and unit-tests the checker against
# positive and negative lock fixtures.
{
  pkgs,
  rootLockPath,
  rootSkillInputs,
  aggregatedLockPath,
}:
let
  inherit (pkgs) lib;
  inherit (import ../lib/unique-skill-repos.nix { inherit lib; }) findDuplicateSkillRepos;

  rootLock = lib.importJSON rootLockPath;
  rootProblems = map (p: "flake.lock: ${p}") (findDuplicateSkillRepos {
    lock = rootLock;
    skillInputs = rootSkillInputs;
  });

  aggregatedProblems =
    if builtins.pathExists aggregatedLockPath then
      let
        subLock = lib.importJSON aggregatedLockPath;
        subSkillInputs = builtins.attrNames (
          builtins.removeAttrs subLock.nodes.root.inputs [
            "nixpkgs"
            "systems"
            "agent-skills-nix"
          ]
        );
      in
      map (p: "sources/aggregated/flake.lock: ${p}") (findDuplicateSkillRepos {
        lock = subLock;
        skillInputs = subSkillInputs;
      })
    else
      [ ];

  # Synthetic fixtures for unit-testing the checker.
  cleanLock = {
    nodes = {
      root.inputs = {
        coding-agent-skills = "coding-agent-skills";
        nixpkgs = "nixpkgs";
      };
      coding-agent-skills.locked = {
        type = "github";
        owner = "nhooey";
        repo = "coding-agent-skills";
        rev = "aaaa";
      };
      nixpkgs.locked = {
        type = "github";
        owner = "NixOS";
        repo = "nixpkgs";
        rev = "bbbb";
      };
    };
  };

  numericSuffixLock = {
    nodes = {
      root.inputs = {
        coding-agent-skills = "coding-agent-skills";
      };
      coding-agent-skills.locked = {
        type = "github";
        owner = "nhooey";
        repo = "coding-agent-skills";
        rev = "aaaa";
      };
      coding-agent-skills_2.locked = {
        type = "github";
        owner = "nhooey";
        repo = "coding-agent-skills";
        rev = "cccc";
      };
    };
  };

  duplicateRepoAliasLock = {
    nodes = {
      root.inputs = {
        coding-agent-skills = "coding-agent-skills";
      };
      coding-agent-skills.locked = {
        type = "github";
        owner = "nhooey";
        repo = "coding-agent-skills";
        rev = "aaaa";
      };
      transitive-alias.locked = {
        type = "github";
        owner = "nhooey";
        repo = "coding-agent-skills";
        rev = "dddd";
      };
    };
  };

  cleanResult = findDuplicateSkillRepos {
    lock = cleanLock;
    skillInputs = [ "coding-agent-skills" ];
  };
  suffixResult = findDuplicateSkillRepos {
    lock = numericSuffixLock;
    skillInputs = [ "coding-agent-skills" ];
  };
  aliasResult = findDuplicateSkillRepos {
    lock = duplicateRepoAliasLock;
    skillInputs = [ "coding-agent-skills" ];
  };

  unitTestProblems =
    lib.optional (
      cleanResult != [ ]
    ) "unit test failed: clean lock reported problems: ${lib.concatStringsSep "; " cleanResult}"
    ++ lib.optional (
      !(builtins.any (lib.hasInfix "coding-agent-skills_2") suffixResult)
    ) "unit test failed: numeric-suffix lock was not rejected"
    ++ lib.optional (
      !(builtins.any (lib.hasInfix "github:nhooey/coding-agent-skills") aliasResult)
    ) "unit test failed: duplicate owner/repo alias lock was not rejected";

  problems = rootProblems ++ aggregatedProblems ++ unitTestProblems;
in
pkgs.runCommand "unique-skill-repos" { } (
  if problems == [ ] then
    "touch $out"
  else
    ''
      cat >&2 <<'EOF'
      Duplicate skill repository lock check failed:
        ${lib.concatStringsSep "\n  " problems}
      EOF
      exit 1
    ''
)
