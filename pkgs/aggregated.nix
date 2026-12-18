# CATEGORY 2 — first-party repos that ship their own Nix flake.
#
# Every input not listed in `infrastructureInputs` (passed in from the root,
# which is where the input declarations must live) is treated as an aggregated
# downstream repo; this module delegates merging their `packages` /
# `legacyPackages` outputs to `nix-dev-modules.lib.aggregatedFor`.
#
# Imported as a plain Nix file by the root flake — NOT a flake input. There are
# no per-item files here: adding an aggregated repo is a matter of adding its
# input block to the root flake.nix; this folds whatever the root passes in
# `inputs`.
{
  inputs,
  infrastructureInputs,
}:
{
  aggregatedFor = inputs.nix-dev-modules.lib.aggregatedFor {
    inherit inputs infrastructureInputs;
    metaKeys = [ "default" ];
  };
}
