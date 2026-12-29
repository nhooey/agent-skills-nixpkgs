{
  aggregated,
  combos,
  infrastructureInputs,
  rootInputs,
}:
{
  inputs,
  self,
  ...
}:
{
  imports = [
    inputs.devshell.flakeModule
    inputs.treefmt-nix.flakeModule
    inputs.nix-dev-modules.flakeModules.treefmt-presets
    inputs.nix-dev-modules.flakeModules.plans-check
  ];

  perSystem =
    { pkgs, system, ... }:
    let
      markdownSentencePerLinePkg = inputs.document-skills.packages.${system}.markdown-sentence-per-line;

      plansPkg = inputs.declarative-plans.packages.${system}.plans;
    in
    {
      nixDevModules = {
        treefmtPresets = {
          enable = true;
          markdown = false;
          inherit markdownSentencePerLinePkg;
        };
        plansCheck = {
          enable = true;
          root = ../.;
          preferencesFile = ".agents/skills/software-design-declarative-plan-graph.preferences.md";
          plansPackage = plansPkg;
        };
      };

      devshells.default = {
        name = "agent-skills-nixpkgs";
        motd = "\n{202}agent-skills-nixpkgs{reset} — run {bold}menu{reset} to list commands.\n";
        packages = [
          markdownSentencePerLinePkg
          plansPkg
          pkgs.babashka
          pkgs.jq
          pkgs.npins
          pkgs.python3
        ];
        commands = [
          # ci
          {
            category = "ci";
            name = "check";
            help = "Run nix flake check";
            command = "nix flake check \"$@\"";
          }

          # dev
          {
            category = "dev";
            name = "fmt";
            help = "Format the tree with treefmt";
            command = "nix fmt \"$@\"";
          }

          # maintenance
          {
            category = "maintenance";
            name = "update-flake";
            help = "Update all flake inputs and rewrite flake.lock";
            command = "nix flake update \"$@\"";
          }
          {
            category = "maintenance";
            name = "update-sources";
            help = "Update vendored third-party sources in npins/sources.json";
            command = "npins update \"$@\"";
          }
        ];
      };

      checks =
        # One `combination-<name>` check per combination: building its env
        # proves every skill it names resolves and no two collide.
        (pkgs.lib.mapAttrs' (
          name: combination: pkgs.lib.nameValuePair "combination-${name}" combination.env.${system}
        ) combos.combinations)
        // {
          # Consume the root's copy of the aggregated repos as an aggregated
          # skills source and verify every skill they expose resolves cleanly.
          aggregated-as-skills-source =
            let
              agg = inputs.agent-skills-nix.lib.mkAggregateSkillsFlake {
                nixpkgs = inputs.nixpkgs;
                systems = [ system ];
                name = "aggregated-check";
                sources = [
                  {
                    source = {
                      packages.${system} = aggregated.aggregatedFor "packages" system;
                      legacyPackages.${system} = aggregated.aggregatedFor "legacyPackages" system;
                    };
                  }
                ];
              };
            in
            pkgs.writeText "aggregated-as-skills-source" (
              builtins.toJSON {
                packages = builtins.attrNames agg.packages.${system};
              }
            );

          unique-skill-repos = import ../tests/unit/unique-skill-repos.nix {
            inherit pkgs;
            rootLockPath = ../flake.lock;
            rootSkillInputs = builtins.attrNames (builtins.removeAttrs rootInputs infrastructureInputs);
          };

          home-manager-module = import ../tests/unit/home-manager-module.nix { inherit pkgs; };

          claude-ai-skill-zips = import ../tests/unit/claude-ai-skill-zips.nix {
            inherit pkgs;
            claudeAiSkillZips = self.packages.${system}.claude-ai-skill-zips;
          };

          catalog = import ../tests/unit/catalog.nix {
            inherit pkgs;
            inherit (self.packages.${system}) catalog;
          };

          check-fragments = import ../tests/unit/check-fragments.nix {
            inherit pkgs system;
            inherit (inputs) agent-skills-nix nix-dev-modules nixpkgs;
            selfPackages = self.packages.${system};
            selfCombinations = combos.combinations;
            liveCatalog = self.packages.${system}.catalog;
          };

          clj-skill = pkgs.runCommand "clj-skill-smoke" { } ''
            ${self.packages.${system}.clj-skill}/bin/clj-skill --help > "$out"
            test -s "$out"
          '';

          # The skill folders the base combination installs, which every family
          # includes, against the list in `tests/fixtures/combination-base-skills.txt`.
          combination-base-skills = pkgs.runCommand "combination-base-skills" {
            installed = combos.combinations.base.env.${system};
            expected = ../tests/fixtures/combination-base-skills.txt;
          } (builtins.readFile ../tests/integration/combination-base-skills.sh);
        };

      treefmt = {
        programs.yamlfmt.enable = true;
        settings.global.excludes = [ "npins/*" ];
      };
    };
}
