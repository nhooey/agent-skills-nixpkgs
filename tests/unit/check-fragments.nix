# Verifies `passthru.checkFragments` propagation across every aggregation layer
# in `agent-skills-nixpkgs` (`pkgs/aggregated.nix`, `mkAggregateSkillsFlake`,
# `mkCombination`, `pkgs/mk-simple-vendored.nix`, and `lib/mk-skills-catalog.nix`)
# and validates `passthru.checkFragments` invariants on live flake outputs.
{
  pkgs,
  system,
  nixpkgs,
  agent-skills-nix,
  nix-dev-modules,
  selfPackages,
  selfCombinations,
  liveCatalog,
}:
let
  inherit (pkgs) lib;

  alphaCf = ../fixtures/check-fragments/alpha.yaml;
  betaCf = ../fixtures/check-fragments/beta.yaml;

  # Synthetic first-party skill flake with two distinct check-fragment catalogs
  # (`alpha`, `beta`) and one plain skill without check fragments (`plain`).
  upstreamFlake = agent-skills-nix.lib.mkAllSkillsFlake {
    inherit nixpkgs;
    systems = [ system ];
    skillsDir = ../fixtures/check-fragments/skills;
    source = {
      owner = "acme";
    };
    checkFragments = {
      alpha = alphaCf;
      beta = betaCf;
    };
  };

  # 1. Category-2 aggregation (`pkgs/aggregated.nix`).
  aggregatedOut = import ../../pkgs/aggregated.nix {
    inputs = {
      inherit nix-dev-modules;
      upstream = upstreamFlake;
    };
    infrastructureInputs = [ "nix-dev-modules" ];
  };
  aggPkgs = aggregatedOut.aggregatedFor "packages" system;

  # 2. `mkAggregateSkillsFlake` (verbatim and `prefix`-wrapped sources).
  aggFlake = agent-skills-nix.lib.mkAggregateSkillsFlake {
    inherit nixpkgs;
    systems = [ system ];
    name = "check-fragments-aggregate";
    sources = [
      {
        source = {
          packages.${system} = aggPkgs;
        };
      }
      {
        source = {
          packages.${system} = aggPkgs;
        };
        prefix = "px";
        skills = [ "alpha" ];
      }
    ];
  };

  # 3. `mkCombination` (single-catalog auto-propagation, nested splicing,
  #    multi-catalog omission on env, and prefixed combination).
  singleCombo = agent-skills-nix.lib.mkCombination {
    inherit nixpkgs;
    systems = [ system ];
    name = "check-fragments-single";
    sources = [
      {
        source = {
          packages.${system} = aggPkgs;
        };
        skills = [
          "alpha"
          "plain"
        ];
      }
    ];
  };

  nestedCombo = agent-skills-nix.lib.mkCombination {
    inherit nixpkgs;
    systems = [ system ];
    name = "check-fragments-nested";
    sources = [
      { source = singleCombo; }
    ];
  };

  multiCombo = agent-skills-nix.lib.mkCombination {
    inherit nixpkgs;
    systems = [ system ];
    name = "check-fragments-multi";
    sources = [
      {
        source = {
          packages.${system} = aggPkgs;
        };
        skills = [
          "alpha"
          "beta"
        ];
      }
    ];
  };

  prefixedCombo = agent-skills-nix.lib.mkCombination {
    inherit nixpkgs;
    systems = [ system ];
    name = "check-fragments-prefixed";
    sources = [
      {
        source = {
          packages.${system} = aggPkgs;
        };
        prefix = "pref";
        skills = [ "alpha" ];
      }
    ];
  };

  # 4. Vendored wrapper (`pkgs/mk-simple-vendored.nix`) through the `overrideAttrs` path.
  vendoredMod = import ../../pkgs/mk-simple-vendored.nix {
    inherit nixpkgs agent-skills-nix;
    src = ../fixtures/check-fragments/vendored;
    skillName = "vendored-skill";
    owner = "vendor";
    licenseFile = "LICENSE";
    checkFragments = betaCf;
  };
  vendoredPkg = vendoredMod.vendoredSkills.${system}."agent-skill-vendor-vendored-skill";
  vendoredSourcePkg = vendoredMod.source.packages.${system}."agent-skill-vendor-vendored-skill";

  # 5. Pre-built skill catalog (`lib/mk-skills-catalog.nix`).
  mkSkillsCatalog = import ../../lib/mk-skills-catalog.nix;
  syntheticCatalog = mkSkillsCatalog {
    inherit pkgs system;
    name = "synthetic-check-fragments-catalog";
    skillPackages = aggPkgs;
    combinations = {
      single = singleCombo;
      prefixed = prefixedCombo;
    };
  };

  # 6. Live output invariants (`passthru.checkFragments` values carry Nix string
  #    context and `packages.catalog` follows the `checkFragmentsBySkill` contract).
  liveDrvs =
    lib.filter lib.isDerivation (builtins.attrValues selfPackages)
    ++ lib.concatMap (
      combo:
      [ combo.env.${system} ]
      ++ lib.filter lib.isDerivation (builtins.attrValues combo.packages.${system})
    ) (builtins.attrValues selfCombinations);

  liveCheckFragmentValues = map (drv: drv.passthru.checkFragments) (
    lib.filter (drv: (drv.passthru or { }) ? checkFragments) liveDrvs
  );

  expectedLiveCheckFragmentSkills = [
    "golang-concurrency"
    "golang-http-services"
    "golang-hygiene"
    "golang-performance"
    "golang-testing"
    "golang-tooling"
    "shell-hygiene"
  ];

  expectedLiveCheckFragmentAggregates = [
    "agent-skills-nhooey-golang-all"
    "agent-skills-nhooey-shell-all"
  ];

  checks = [
    {
      ok = aggPkgs."agent-skill-acme-alpha".passthru.checkFragments == alphaCf;
      msg = "pkgs/aggregated.nix dropped passthru.checkFragments on alpha";
    }
    {
      ok = aggPkgs."agent-skill-acme-beta".passthru.checkFragments == betaCf;
      msg = "pkgs/aggregated.nix dropped passthru.checkFragments on beta";
    }
    {
      ok = !(aggPkgs."agent-skill-acme-plain".passthru ? checkFragments);
      msg = "pkgs/aggregated.nix unexpectedly attached passthru.checkFragments on plain";
    }
    {
      ok = builtins.hasContext "${aggPkgs."agent-skill-acme-alpha".passthru.checkFragments}";
      msg = "aggregated alpha passthru.checkFragments lost Nix string context";
    }
    {
      ok = aggFlake.packages.${system}."agent-skill-acme-alpha".passthru.checkFragments == alphaCf;
      msg = "mkAggregateSkillsFlake dropped passthru.checkFragments on verbatim source";
    }
    {
      ok = aggFlake.packages.${system}."agent-skill-px-alpha".passthru.checkFragments == alphaCf;
      msg = "mkAggregateSkillsFlake dropped passthru.checkFragments on prefixed source";
    }
    {
      ok = !(aggFlake.packages.${system}."agent-skill-acme-plain".passthru ? checkFragments);
      msg = "mkAggregateSkillsFlake unexpectedly attached passthru.checkFragments on plain";
    }
    {
      ok = singleCombo.packages.${system}."agent-skill-acme-alpha".passthru.checkFragments == alphaCf;
      msg = "mkCombination dropped per-skill passthru.checkFragments";
    }
    {
      ok = singleCombo.env.${system}.passthru.checkFragments == alphaCf;
      msg = "mkCombination did not auto-propagate single unique checkFragments onto env";
    }
    {
      ok = builtins.hasContext "${singleCombo.env.${system}.passthru.checkFragments}";
      msg = "mkCombination env passthru.checkFragments lost Nix string context";
    }
    {
      ok =
        nestedCombo.packages.${system}."agent-skill-acme-alpha".passthru.checkFragments == alphaCf
        && nestedCombo.env.${system}.passthru.checkFragments == alphaCf;
      msg = "nested mkCombination splicing failed to propagate passthru.checkFragments";
    }
    {
      ok =
        multiCombo.packages.${system}."agent-skill-acme-alpha".passthru.checkFragments == alphaCf
        && multiCombo.packages.${system}."agent-skill-acme-beta".passthru.checkFragments == betaCf
        && !(multiCombo.env.${system}.passthru ? checkFragments);
      msg = "multi-catalog mkCombination must preserve per-skill checkFragments and omit ambiguous env checkFragments";
    }
    {
      ok =
        prefixedCombo.packages.${system}."agent-skill-pref-alpha".passthru.checkFragments == alphaCf
        && prefixedCombo.env.${system}.passthru.checkFragments == alphaCf;
      msg = "prefixed mkCombination failed to propagate passthru.checkFragments";
    }
    {
      ok =
        vendoredPkg.passthru.checkFragments == betaCf
        && vendoredSourcePkg.passthru.checkFragments == betaCf;
      msg = "pkgs/mk-simple-vendored.nix failed to preserve passthru.checkFragments across overrideAttrs";
    }
    {
      ok = !(syntheticCatalog.passthru ? checkFragments);
      msg = "mkSkillsCatalog must not attach multi-skill attrset to passthru.checkFragments";
    }
    {
      ok =
        syntheticCatalog.passthru.checkFragmentsBySkill == {
          alpha = alphaCf;
          beta = betaCf;
          pref-alpha = alphaCf;
        };
      msg = "mkSkillsCatalog passthru.checkFragmentsBySkill did not match expected skills";
    }
    {
      ok = lib.all (v: builtins.hasContext "${v}") (
        builtins.attrValues syntheticCatalog.passthru.checkFragmentsBySkill
      );
      msg = "mkSkillsCatalog checkFragmentsBySkill lost Nix string context";
    }
    {
      ok = lib.all (v: builtins.hasContext "${v}") liveCheckFragmentValues;
      msg = "live flake outputs carry passthru.checkFragments without Nix string context";
    }
    {
      ok =
        !(liveCatalog.passthru ? checkFragments)
        && builtins.isAttrs (liveCatalog.passthru.checkFragmentsBySkill or null)
        && lib.all (v: builtins.hasContext "${v}") (
          builtins.attrValues liveCatalog.passthru.checkFragmentsBySkill
        );
      msg = "live packages.catalog checkFragments passthru contract failed";
    }
    {
      ok = lib.all (
        name: (liveCatalog.passthru.checkFragmentsBySkill or { }) ? ${name}
      ) expectedLiveCheckFragmentSkills;
      msg = "live packages.catalog.passthru.checkFragmentsBySkill missing expected live skills";
    }
    {
      ok = lib.all (
        pkgName: (selfPackages.${pkgName}.passthru or { }) ? checkFragments
      ) expectedLiveCheckFragmentAggregates;
      msg = "live aggregate skill packages missing expected passthru.checkFragments";
    }
  ];

  failures = map (c: c.msg) (lib.filter (c: !c.ok) checks);
in
assert lib.assertMsg (failures == [ ]) (
  "check-fragments propagation test failed:\n  - " + lib.concatStringsSep "\n  - " failures
);
pkgs.runCommand "check-fragments-test" {
  catalog = syntheticCatalog;
  alphaCf = "${alphaCf}";
  betaCf = "${betaCf}";
  nativeBuildInputs = [ pkgs.jq ];
} (builtins.readFile ../helpers/check-fragments-catalog-check.sh)
