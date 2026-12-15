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
    inputs.treefmt-nix.flakeModule
  ];

  perSystem =
    { pkgs, system, ... }:
    let
      markdownSentencePerLinePkg = inputs.document-skills.packages.${system}.markdown-sentence-per-line;

      plansPkg = inputs.declarative-plans.packages.${system}.plans;
    in
    {
      devshells.default = {
        name = "agent-skills-nixpkgs";
        motd = "\n{202}agent-skills-nixpkgs{reset} — run {bold}menu{reset} to list commands.\n";
        packages = [
          markdownSentencePerLinePkg
          plansPkg
          pkgs.babashka
          pkgs.jq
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
            rootSkillInputs =
              builtins.attrNames (builtins.removeAttrs rootInputs infrastructureInputs)
              ++ builtins.filter (pkgs.lib.hasSuffix "-src") (builtins.attrNames rootInputs);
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

          # The skill folders the base combination installs, which every family
          # includes, against the list in `tests/fixtures/combination-base-skills.txt`.
          combination-base-skills = pkgs.runCommand "combination-base-skills" {
            installed = combos.combinations.base.env.${system};
            expected = ../tests/fixtures/combination-base-skills.txt;
          } (builtins.readFile ../tests/integration/combination-base-skills.sh);

          plans =
            pkgs.runCommand "plans-check"
              {
                src = pkgs.lib.fileset.toSource {
                  root = ../.;
                  fileset = pkgs.lib.fileset.unions [
                    ../plans
                    ../.agents/skills/software-design-declarative-plan-graph.preferences.md
                  ];
                };
                nativeBuildInputs = [
                  plansPkg
                  pkgs.jq
                ];
              }
              ''
                set -euo pipefail
                out_json=$(plans -C "$src" check --json)
                echo "$out_json"
                jq -e '.ok == true and (.errors | length == 0) and (.warnings | length == 0)' <<<"$out_json" >/dev/null
                touch "$out"
              '';
        };

      treefmt = {
        projectRootFile = "flake.nix";
        programs = {
          nixfmt.enable = true;
          shfmt = {
            enable = true;
            indent_size = 2;
          };
          yamlfmt.enable = true;
        };
        settings.formatter.markdown-sentence-per-line = {
          command = pkgs.lib.getExe markdownSentencePerLinePkg;
          includes = [ "*.md" ];
        };
      };
    };
}
