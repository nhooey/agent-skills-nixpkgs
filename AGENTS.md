# agent-skills-nixpkgs

A Nix aggregator for agent skills.
`pkgs/` wraps third-party skill repositories that ship no flake, `pkgs/aggregated.nix` merges the first-party skill repositories that do, and `pkgs/combinations/` defines curated unions of both, among them one combination per repository family in `families.nix`.
The build and install logic lives in `nhooey/agent-skills-nix`.
Use `nix-flake-bump-cascade` to bump skill inputs across this repository and downstream consumers.

## Build and test

- `nix develop`: the dev shell, with the `check`, `fmt`, `update-flake`, and `update-sources` commands; project skills are declared in `.agents/skills.yaml` (the `skill-packaging` family) and reconciled into `.agents/skills/` on shell entry when `agent-skills-catalog-reconcile` is installed.
- `nix flake check`: builds every combination and every aggregated skill, builds the dev-shell reconcile app over the aggregated skills, runs the home-manager module's activation script against fake skills (`tests/unit/home-manager-module.nix`), and fails on any file `nix fmt` would change.
- `nix fmt`: formats every file.
