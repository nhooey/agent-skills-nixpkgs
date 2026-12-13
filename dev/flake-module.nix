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
      # `scripts/skillspkgs` as a command; `nix`, `git`, and `gh` come from
      # the user's own PATH, as they do for the rest of their work.
      skillspkgs-tool = pkgs.writeShellApplication {
        name = "skillspkgs";
        runtimeInputs = [ pkgs.jq ];
        text = builtins.readFile ../scripts/skillspkgs;
      };

      markdownSentencePerLinePkg = inputs.document-skills.packages.${system}.markdown-sentence-per-line;

      plansPkg = inputs.declarative-plans.packages.${system}.plans;
    in
    {
      devshells.default = {
        name = "agent-skills-nixpkgs";
        motd = "\n{202}agent-skills-nixpkgs{reset} — run {bold}menu{reset} to list commands.\n";
        devshell.startup.skills-nudge.text = builtins.readFile ../nix/skills-nudge.sh;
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
            package = skillspkgs-tool;
            help = "Bump skill inputs and keep the sources/aggregated lock in step (skillspkgs --help)";
          }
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
          # `sources/aggregated/flake.{nix,lock}` is a second copy of the
          # category-2 inputs (see its header), and bumping the root's lock
          # leaves its lock behind. A stale rev there can stop evaluating under
          # the `agent-skills-nix` it pins while the root still works. Fail if it
          # declares a different repo set or locks any of them (or
          # `agent-skills-nix`) at a different rev than the root; its own
          # `nix flake check` then evaluates it as a skills source.
          aggregated-subflake-in-sync =
            let
              inherit (pkgs) lib;
              rootLock = lib.importJSON ../flake.lock;
              subLock = lib.importJSON ../sources/aggregated/flake.lock;
              # A `follows` input is a path list, not a node name; it pins nothing.
              revOf =
                lock: name:
                let
                  node = lock.nodes.root.inputs.${name} or null;
                in
                if builtins.isString node then lock.nodes.${node}.locked.rev else null;
              rootRepos = builtins.attrNames (builtins.removeAttrs rootInputs infrastructureInputs);
              subRepos = builtins.attrNames (
                builtins.removeAttrs subLock.nodes.root.inputs [
                  "nixpkgs"
                  "systems"
                  "agent-skills-nix"
                ]
              );
              missing = lib.subtractLists subRepos rootRepos;
              extra = lib.subtractLists rootRepos subRepos;
              drifted = builtins.filter (n: revOf rootLock n != revOf subLock n) (
                [ "agent-skills-nix" ] ++ lib.intersectLists rootRepos subRepos
              );
              problems =
                map (n: "missing from sources/aggregated: ${n}") missing
                ++ map (n: "not aggregated by the root: ${n}") extra
                ++ map (
                  n:
                  "${n}: root locks ${toString (revOf rootLock n)}, sources/aggregated locks ${toString (revOf subLock n)}"
                ) drifted;
            in
            pkgs.runCommand "aggregated-subflake-in-sync" { } (
              if problems == [ ] then
                "touch $out"
              else
                ''
                  cat >&2 <<'EOF'
                  sources/aggregated/flake.{nix,lock} has drifted from the root flake:
                    ${lib.concatStringsSep "\n  " problems}
                  Declare the same repos in both, then pin the sub-flake to the root's revs
                  by running `skillspkgs sync-aggregated` in the dev shell.
                  EOF
                  exit 1
                ''
            );

          # The same check `nix flake check ./sources/aggregated` runs, over the
          # root's copy of the aggregated repos, which the check above holds at
          # the sub-flake's revs: consume them as a dev-shell skills source and
          # build the reconcile app over every skill they expose.
          aggregated-as-skills-source =
            let
              devshell = inputs.agent-skills-nix.lib.mkDevshellSkillsFlake {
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
                packages = builtins.attrNames devshell.packages.${system};
                reconcile = devshell.apps.${system}.reconcile.program;
              }
            );

          unique-skill-repos = import ../tests/unique-skill-repos.nix {
            inherit pkgs;
            rootLockPath = ../flake.lock;
            rootSkillInputs =
              builtins.attrNames (builtins.removeAttrs rootInputs infrastructureInputs)
              ++ builtins.filter (pkgs.lib.hasSuffix "-src") (builtins.attrNames rootInputs);
            aggregatedLockPath = ../sources/aggregated/flake.lock;
          };

          home-manager-module = import ../tests/home-manager-module.nix { inherit pkgs; };

          claude-ai-skill-zips = import ../tests/claude-ai-skill-zips.nix {
            inherit pkgs;
            claudeAiSkillZips = self.packages.${system}.claude-ai-skill-zips;
          };

          catalog = import ../tests/catalog.nix {
            inherit pkgs;
            inherit (self.packages.${system}) catalog;
          };

          # The skill folders the base combination installs, which every family
          # includes, against the list in `tests/combination-base-skills.txt`.
          combination-base-skills = pkgs.runCommand "combination-base-skills" {
            installed = combos.combinations.base.env.${system};
            expected = ../tests/combination-base-skills.txt;
          } (builtins.readFile ../tests/combination-base-skills.sh);

          # Lint `scripts/skillspkgs` and unit-test its pure functions.
          skillspkgs-tool =
            pkgs.runCommand "skillspkgs-tool-test"
              {
                src = pkgs.lib.fileset.toSource {
                  root = ../.;
                  fileset = pkgs.lib.fileset.unions [
                    ../scripts/skillspkgs
                    ../tests/skillspkgs.bats
                  ];
                };
                nativeBuildInputs = [
                  pkgs.bats
                  pkgs.jq
                  pkgs.shellcheck
                ];
              }
              ''
                cd $src
                shellcheck --external-sources scripts/skillspkgs tests/skillspkgs.bats
                bats tests/skillspkgs.bats
                touch $out
              '';

          plans =
            pkgs.runCommand "plans-check"
              {
                src = pkgs.lib.fileset.toSource {
                  root = ../.;
                  fileset = pkgs.lib.fileset.unions [
                    ../agents/plans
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
