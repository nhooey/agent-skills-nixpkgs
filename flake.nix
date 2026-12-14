{
  description = "agent-skills-nixpkgs — Claude Code skills aggregator across three categories: (1) vendored third-party skills with no upstream flake, (2) first-party nhooey repos that ship their own flake, and (3) curated cross-cutting skill combinations.";

  # =====================================================================
  # Three categories of skill packages
  # =====================================================================
  # `pkgs/` holds the things we build (category 1); `sources/` holds how we
  # aggregate and combine (categories 2 and 3). The root `import`s each category's
  # `default.nix` as plain Nix; a sibling flake.{nix,lock} provides a standalone
  # `?dir=` face. The vendored/combinations folds auto-discover their members, so
  # adding a skill is mostly a matter of dropping in a new file or directory.
  # 1. VENDORED third-party skills — upstream ships no Nix flake, so we package
  #    them here from `flake = false` `*-src` inputs. Each skill is self-contained
  #    under pkgs/<name>/: a canonical `default.nix` (build + category contract)
  #    and (superpowers / daymade) `packs.nix`. pkgs/default.nix auto-discovers
  #    and folds them; the root passes each skill's locked source via the `srcs`
  #    map below. Per-skill packages land in `packages.<sys>` under
  #    `agent-skill-<name>`.
  # 2. AGGREGATED first-party repos — they ship their own flake; we merge
  #    their `packages` / `legacyPackages` in (sources/aggregated/). To add
  #    one, drop in a single input block: every input not listed in
  #    `infrastructureInputs` is treated as an aggregated downstream repo, so
  #
  #        nix run github:nhooey/agent-skills-nixpkgs#<name>
  #
  #    works for any package any of your repos exposes. Last-write-wins on
  #    name collisions; rename in the source repo to disambiguate.
  # 3. COMBINATIONS — curated unions of skills already provided by (1)/(2),
  #    built via `mkCombination` (sources/combinations/<name>.nix) and exposed
  #    under their own `combinations.<name>` output, deliberately kept OUT of
  #    `packages.<sys>`.
  #
  # Why the root imports each category's `default.nix` as plain Nix (not `path:` /
  # `?dir=` sub-flake inputs): Garnix's evaluator rejects `path:` flake inputs when
  # this flake is consumed transitively (e.g. from nur-packages). The standalone
  # sub-flakes under `sources/*/flake.nix` remain on disk for direct
  # `github:nhooey/agent-skills-nixpkgs?dir=sources/<category>` consumption.
  inputs = {
    # ---- infrastructure ----
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    # `agent-skills-nix` is the builder library (mkSkillFlake / mkAllSkillsFlake /
    # mkAggregateSkillsFlake / mkCombination / mkSkillsEnv) used to build
    # categories 1 and 3. It is also the single source of truth for the shared
    # builder infra: flake-parts / systems / devshell below alias onto its
    # copies rather than pinning their own, so each collapses to one node in
    # the lock instead of being pinned twice.
    agent-skills-nix = {
      url = "github:nhooey/agent-skills-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    flake-parts.follows = "agent-skills-nix/flake-parts";
    systems.follows = "agent-skills-nix/systems";
    devshell.follows = "agent-skills-nix/devshell";

    # ---- CATEGORY 2: first-party repos that ship their own flake (aggregated) ----
    # `agent-skills-nix.follows` keeps these on the same agent-skills-nix rev as
    # agent-skills-nixpkgs itself. Without it, consumers (e.g. nur-packages) see multiple
    # agent-skills-nix nodes in their lock, and the home-manager activation module
    # (loaded from one rev) and the skill derivations (built under another) can
    # drift on their `passthru` contract — e.g. `flakeSkillName missing` at
    # `darwin-rebuild switch` time.
    # Each source repo below follows the shared infra inputs (systems /
    # flake-parts / devshell) onto this flake's copies — which in turn follow
    # agent-skills-nix's — so the lock keeps one node per infra flake instead
    # of one per source. The aggregated graph is otherwise dominated by
    # duplicate nix-systems / flake-parts / devshell subtrees.
    coding-agent-skills = {
      url = "github:nhooey/coding-agent-skills";
      inputs = {
        nixpkgs.follows = "nixpkgs";
        systems.follows = "systems";
        flake-parts.follows = "flake-parts";
        devshell.follows = "devshell";
        treefmt-nix.follows = "document-skills/treefmt-nix";
        agent-skills-nix.follows = "agent-skills-nix";
        agent-plugins-nix.inputs = {
          nixpkgs.follows = "nixpkgs";
          systems.follows = "systems";
          flake-parts.follows = "flake-parts";
        };
        document-skills.follows = "document-skills";
      };
    };
    data-skills = {
      url = "github:nhooey/data-skills";
      inputs = {
        nixpkgs.follows = "nixpkgs";
        systems.follows = "systems";
        flake-parts.follows = "flake-parts";
        devshell.follows = "devshell";
        treefmt-nix.follows = "document-skills/treefmt-nix";
        agent-skills-nix.follows = "agent-skills-nix";
      };
    };
    document-skills = {
      url = "github:nhooey/document-skills";
      inputs = {
        nixpkgs.follows = "nixpkgs";
        systems.follows = "systems";
        flake-parts.follows = "flake-parts";
        devshell.follows = "devshell";
        agent-skills-nix.follows = "agent-skills-nix";
      };
    };
    git-skills = {
      url = "github:nhooey/git-skills";
      inputs = {
        nixpkgs.follows = "nixpkgs";
        systems.follows = "systems";
        flake-parts.follows = "flake-parts";
        devshell.follows = "devshell";
        treefmt-nix.follows = "document-skills/treefmt-nix";
        agent-skills-nix.follows = "agent-skills-nix";
        agent-plugins-nix.follows = "coding-agent-skills/agent-plugins-nix";
        document-skills.follows = "document-skills";
        # Keep `nixpkgs` un-overridden on Crane/Rust flakes (`git-marshal`,
        # `git-worktree-manager`) so `craneLib.buildDepsOnly` stays cache-aligned.
        git-marshal.inputs = {
          systems.follows = "systems";
          flake-parts.follows = "flake-parts";
          crane.follows = "coding-agent-skills/crane";
        };
        git-worktree-manager.inputs = {
          systems.follows = "systems";
          flake-parts.follows = "flake-parts";
          devshell.follows = "devshell";
          treefmt-nix.follows = "document-skills/treefmt-nix";
          crane.follows = "coding-agent-skills/crane";
          cli-plugins.follows = "git-skills/git-marshal/cli-plugins";
        };
      };
    };
    macos-skills = {
      url = "github:nhooey/macos-skills";
      inputs = {
        nixpkgs.follows = "nixpkgs";
        systems.follows = "systems";
        flake-parts.follows = "flake-parts";
        devshell.follows = "devshell";
        treefmt-nix.follows = "document-skills/treefmt-nix";
        agent-skills-nix.follows = "agent-skills-nix";
        document-skills.follows = "document-skills";
      };
    };
    nix-gstack = {
      url = "github:nhooey/nix-gstack";
      inputs = {
        nixpkgs.follows = "nixpkgs";
        systems.follows = "systems";
        flake-parts.follows = "flake-parts";
        devshell.follows = "devshell";
        treefmt-nix.follows = "document-skills/treefmt-nix";
        agent-skills-nix.follows = "agent-skills-nix";
        document-skills.follows = "document-skills";
      };
    };
    nix-microsoft-skills = {
      url = "github:nhooey/nix-microsoft-skills";
      inputs = {
        nixpkgs.follows = "nixpkgs";
        systems.follows = "systems";
        flake-parts.follows = "flake-parts";
        devshell.follows = "devshell";
        treefmt-nix.follows = "document-skills/treefmt-nix";
        agent-skills-nix.follows = "agent-skills-nix";
        document-skills.follows = "document-skills";
      };
    };
    nix-skills = {
      url = "github:nhooey/nix-skills";
      inputs = {
        nixpkgs.follows = "nixpkgs";
        systems.follows = "systems";
        flake-parts.follows = "flake-parts";
        agent-skills-nix.follows = "agent-skills-nix";
      };
    };
    python-skills = {
      url = "github:nhooey/python-skills";
      inputs = {
        nixpkgs.follows = "nixpkgs";
        systems.follows = "systems";
        flake-parts.follows = "flake-parts";
        devshell.follows = "devshell";
        treefmt-nix.follows = "document-skills/treefmt-nix";
        agent-skills-nix.follows = "agent-skills-nix";
        document-skills.follows = "document-skills";
      };
    };
    rust-skills = {
      url = "github:nhooey/rust-skills";
      inputs = {
        nixpkgs.follows = "nixpkgs";
        systems.follows = "systems";
        flake-parts.follows = "flake-parts";
        devshell.follows = "devshell";
        treefmt-nix.follows = "document-skills/treefmt-nix";
        agent-skills-nix.follows = "agent-skills-nix";
      };
    };
    shell-skills = {
      url = "github:nhooey/shell-skills";
      inputs = {
        nixpkgs.follows = "nixpkgs";
        systems.follows = "systems";
        flake-parts.follows = "flake-parts";
        devshell.follows = "devshell";
        treefmt-nix.follows = "document-skills/treefmt-nix";
        agent-skills-nix.follows = "agent-skills-nix";
        document-skills.follows = "document-skills";
        skill-authoring-skills.follows = "skill-authoring-skills";
      };
    };
    skill-authoring-skills = {
      url = "github:nhooey/skill-authoring-skills";
      inputs = {
        nixpkgs.follows = "nixpkgs";
        systems.follows = "systems";
        flake-parts.follows = "flake-parts";
        agent-skills-nix.follows = "agent-skills-nix";
      };
    };
    software-design-skills = {
      url = "github:nhooey/software-design-skills";
      inputs = {
        nixpkgs.follows = "nixpkgs";
        systems.follows = "systems";
        flake-parts.follows = "flake-parts";
        devshell.follows = "devshell";
        treefmt-nix.follows = "document-skills/treefmt-nix";
        agent-skills-nix.follows = "agent-skills-nix";
        document-skills.follows = "document-skills";
      };
    };
    typescript-skills = {
      url = "github:nhooey/typescript-skills";
      inputs = {
        nixpkgs.follows = "nixpkgs";
        systems.follows = "systems";
        flake-parts.follows = "flake-parts";
        devshell.follows = "devshell";
        treefmt-nix.follows = "document-skills/treefmt-nix";
        agent-skills-nix.follows = "agent-skills-nix";
        document-skills.follows = "document-skills";
      };
    };
    writing-skills = {
      url = "github:nhooey/writing-skills";
      inputs = {
        nixpkgs.follows = "nixpkgs";
        systems.follows = "systems";
        flake-parts.follows = "flake-parts";
        devshell.follows = "devshell";
        treefmt-nix.follows = "document-skills/treefmt-nix";
        agent-skills-nix.follows = "agent-skills-nix";
        document-skills.follows = "document-skills";
      };
    };
    xtdb-skills = {
      url = "github:nhooey/xtdb-skills";
      inputs = {
        nixpkgs.follows = "nixpkgs";
        systems.follows = "systems";
        flake-parts.follows = "flake-parts";
        devshell.follows = "devshell";
        treefmt-nix.follows = "document-skills/treefmt-nix";
        agent-skills-nix.follows = "agent-skills-nix";
        document-skills.follows = "document-skills";
        skill-authoring-skills.follows = "skill-authoring-skills";
      };
    };

    # ---- CATEGORY 1: vendored third-party sources, no upstream flake (built inline) ----
    # No rev in the URL — `flake.lock` pins these (run `nix flake update <src>`
    # to bump). Embedding a rev would double-pin and make the lock a no-op.
    agent-stuff-src = {
      url = "github:mitsuhiko/agent-stuff";
      flake = false;
    };
    anthropics-skills-src = {
      url = "github:anthropics/skills";
      flake = false;
    };
    apollographql-skills-src = {
      url = "github:apollographql/skills";
      flake = false;
    };
    caveman-src = {
      url = "github:JuliusBrussee/caveman";
      flake = false;
    };
    citypaul-dotfiles-src = {
      url = "github:citypaul/.dotfiles";
      flake = false;
    };
    clojure-malli-skill-src = {
      url = "github:stoating/clojure-malli-skill";
      flake = false;
    };
    clojure-shadow-cljs-skill-src = {
      url = "github:stoating/clojure-shadow-cljs-skill";
      flake = false;
    };
    clojure-skills-src = {
      url = "github:chaploud/clojure-skills";
      flake = false;
    };
    cursor-plugins-src = {
      url = "github:cursor/plugins";
      flake = false;
    };
    daymade-skills-src = {
      url = "github:daymade/claude-code-skills";
      flake = false;
    };
    humanizer-src = {
      url = "github:blader/humanizer";
      flake = false;
    };
    leonardomso-rust-skills-src = {
      url = "github:leonardomso/rust-skills";
      flake = false;
    };
    low-level-dev-skills-src = {
      url = "github:mohitmishra786/low-level-dev-skills";
      flake = false;
    };
    mattpocock-skills-src = {
      url = "github:mattpocock/skills";
      flake = false;
    };
    opinionated-claude-skills-src = {
      url = "github:Pyroxin/opinionated-claude-skills";
      flake = false;
    };
    rust-dev-skills-src = {
      url = "github:saizul/rust-dev-skills";
      flake = false;
    };
    superpowers-src = {
      url = "github:obra/superpowers";
      flake = false;
    };
    trailofbits-skills-src = {
      url = "github:trailofbits/skills";
      flake = false;
    };
    vercel-labs-agent-skills-src = {
      url = "github:vercel-labs/agent-skills";
      flake = false;
    };
    younes-io-agent-skills-src = {
      url = "github:younes-io/agent-skills";
      flake = false;
    };
  };

  outputs =
    {
      self,
      nixpkgs,
      flake-parts,
      agent-skills-nix,
      anthropics-skills-src,
      humanizer-src,
      superpowers-src,
      nix-skills,
      ...
    }@inputs:
    let
      forSystems = nixpkgs.lib.genAttrs (import inputs.systems);

      # Inputs that power this flake itself, not downstream package repos.
      # Everything else in `inputs` is an aggregated category-2 repo. Keep in
      # sync with the input declarations above.
      infrastructureInputs = [
        "self"
        "nixpkgs"
        "flake-parts"
        "systems"
        "devshell"
        "agent-skills-nix"
        "agent-stuff-src"
        "anthropics-skills-src"
        "apollographql-skills-src"
        "caveman-src"
        "citypaul-dotfiles-src"
        "clojure-malli-skill-src"
        "clojure-shadow-cljs-skill-src"
        "clojure-skills-src"
        "cursor-plugins-src"
        "daymade-skills-src"
        "humanizer-src"
        "leonardomso-rust-skills-src"
        "low-level-dev-skills-src"
        "mattpocock-skills-src"
        "opinionated-claude-skills-src"
        "rust-dev-skills-src"
        "superpowers-src"
        "trailofbits-skills-src"
        "vercel-labs-agent-skills-src"
        "younes-io-agent-skills-src"
      ];

      # The three source categories, each in its own subdirectory under
      # ./sources/. The root imports each subdir's `default.nix` as plain Nix (no
      # `path:` inputs — see the header comment); each subdir's sibling
      # flake.{nix,lock} is for standalone `?dir=sources/<cat>` consumption only.
      vendored = import ./pkgs {
        inherit nixpkgs agent-skills-nix;
        # Locked sources keyed by pkgs/<name> dir; each module slices its own
        # subpath (e.g. skill-creator reads `skills/skill-creator`).
        srcs = import ./pkgs/srcs.nix inputs;
      };
      aggregated = import ./sources/aggregated {
        inherit nixpkgs inputs infrastructureInputs;
      };
      combos = import ./sources/combinations {
        inherit
          nixpkgs
          agent-skills-nix
          forSystems
          ;
        vendoredSources = vendored.sources;
        systems = import inputs.systems;
        # The category-2 repos the combinations pick skills from.
        skillSources = {
          inherit (inputs)
            coding-agent-skills
            git-skills
            nix-skills
            python-skills
            rust-skills
            skill-authoring-skills
            software-design-skills
            typescript-skills
            ;
        };
      };
    in
    flake-parts.lib.mkFlake { inherit inputs; } {
      systems = import inputs.systems;
      # Partition development-only outputs (`checks`, `devShells`, `formatter`)
      # into `./dev`, keeping `treefmt-nix` and `declarative-plans` out of the
      # root flake inputs for downstream consumers.
      imports = [
        inputs.flake-parts.flakeModules.partitions
      ];

      partitionedAttrs = {
        checks = "dev";
        devShells = "dev";
        formatter = "dev";
      };

      partitions.dev = {
        extraInputsFlake = ./dev;
        module = {
          imports = [
            inputs.devshell.flakeModule
            (import ./dev/flake-module.nix {
              inherit
                aggregated
                combos
                infrastructureInputs
                ;
              rootInputs = inputs;
            })
          ];
        };
      };

      flake = {
        lib = {
          mkClaudeAiSkillZips = import ./lib/mk-claude-ai-skill-zips.nix;
          mkSkillsCatalog = import ./lib/mk-skills-catalog.nix;
        };

        homeManagerModules.default = import ./lib/home-manager-module.nix;

        templates.default = {
          path = ./templates/skills-repo;
          description = "A first-party Claude Code skills repo using agent-skills-nix.lib.mkAllSkillsFlake";
        };

        # Category 3 — kept OUT of `packages.<sys>`. Each combination is a
        # system-parametric mkCombination result: `env.<sys>` (a single
        # home-manager package) and `packages.<sys>` (so the whole combination
        # is itself a valid `{ source = …; }`). Other repos import these directly.
        inherit (combos) combinations;
      };

      perSystem =
        { system, ... }:
        let
          pkgs = nixpkgs.legacyPackages.${system};
          allSkillPackages =
            (aggregated.aggregatedFor "packages" system) // vendored.vendoredSkillsFor system;
          mkClaudeAiSkillZips = import ./lib/mk-claude-ai-skill-zips.nix;
          mkSkillsCatalog = import ./lib/mk-skills-catalog.nix;
          catalog = mkSkillsCatalog {
            inherit pkgs system;
            skillPackages = allSkillPackages;
            inherit (combos) combinations;
            rev = self.rev or self.dirtyRev or null;
          };
          # Curated non-coding-agent user-level skills (writing, Markdown,
          # document, and data) for Claude.ai custom skill uploads.
          claudeAiSkillZips = mkClaudeAiSkillZips {
            inherit pkgs;
            skills = [
              allSkillPackages.agent-skill-blader-humanizer
              allSkillPackages.agent-skill-nhooey-data-hygiene
              allSkillPackages.agent-skill-nhooey-markdown-hygiene
              allSkillPackages.agent-skill-nhooey-writing-hygiene
            ];
          };
        in
        {
          # Categories 2 (aggregated) + 1 (vendored), per-skill packages plus
          # the pre-built skill catalog and curated Claude.ai upload ZIP bundle.
          packages = allSkillPackages // {
            inherit catalog;
            claude-ai-skill-zips = claudeAiSkillZips;
          };

          legacyPackages = aggregated.aggregatedFor "legacyPackages" system;
        };
    };
}
