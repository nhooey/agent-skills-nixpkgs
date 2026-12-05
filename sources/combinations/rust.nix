# The `rust` combination — composable Rust language layer.
# Deliberately omits `base` and family combinations so any repository can pair
# `combinations.<family>` with `combinations.rust`.
{
  nixpkgs,
  agent-skills-nix,
  systems,
  skillSources,
  vendoredSources,
  ...
}:
let
  rust = agent-skills-nix.lib.mkCombination {
    inherit nixpkgs systems;
    name = "skillspkgs-rust";
    envName = "agent-skills-rust";
    packagePrefix = "agent-skill-";
    sources = [
      {
        source = skillSources.rust-skills;
        skills = [
          "rust-hygiene-functional-style"
        ];
      }
      {
        source = vendoredSources."leonardomso-rust-skills";
      }
      {
        source = vendoredSources."rust-dev-skills";
        skills = [
          "rust-async-review"
          "rust-workspace-setup"
          "rust-error-handling"
          "rust-testing-benches"
        ];
      }
      {
        source = vendoredSources."low-level-dev-skills";
        skills = [
          "rust-build-times"
          "rust-profiling"
          "rust-sanitizers-miri"
          "rust-async-internals"
          "rust-debugging"
          "rust-unsafe"
        ];
      }
    ];
  };
in
{
  reconcileScriptFor = rust.reconcileScript;
  combinations.rust = rust;
}
