# The `refactoring` combination — composable architectural-deepening,
# property-based testing, and differential-review layer.
# Deliberately omits `base` and family combinations so families (and individual
# repositories) can splice `{ source = refactoring; }` cleanly.
{
  nixpkgs,
  agent-skills-nix,
  systems,
  vendoredSources,
  ...
}:
let
  refactoring = agent-skills-nix.lib.mkCombination {
    inherit nixpkgs systems;
    name = "agent-skills-nixpkgs-refactoring";
    envName = "agent-skills-refactoring";
    packagePrefix = "agent-skill-";
    sources = [
      {
        source = vendoredSources.trailofbits;
        prefix = "trailofbits";
        skills = [
          "property-based-testing"
          "differential-review"
        ];
      }
      {
        source = vendoredSources.mattpocock;
        skills = [
          "improve-codebase-architecture"
          "codebase-design"
        ];
      }
    ];
  };
in
{
  reconcileScriptFor = refactoring.reconcileScript;
  combinations.refactoring = refactoring;
}
