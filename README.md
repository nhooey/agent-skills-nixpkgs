# agent-skills-nixpkgs

A Nix aggregator for [Claude Code Agent Skills](https://docs.claude.com/), packaged across three categories:

1. **Vendored third-party skills** (`pkgs/`) — upstream repos that don't ship a Nix flake, wrapped here.
2. **Aggregated first-party repos** (`sources/aggregated/`) — `nhooey` repos that ship their own flake, merged in.
3. **Combinations** (`sources/combinations/`) — curated unions of skills already provided by (1) and (2).

The build/install/uninstall/preview/reap logic lives in [`nhooey/agent-skills-nix`](https://github.com/nhooey/agent-skills-nix); this repo wires it together.

## Category 1 — vendored third-party wrappers (`pkgs/`)

Each subdirectory under `pkgs/` is a thin Nix wrapper (`default.nix`) that:

- Consumes a `flake = false` upstream input pinned in the root `flake.lock`.
- Delegates the skill build to `agent-skills-nix` via `lib.mkSkillFlake` or `lib.mkAllSkillsFlake`.
- Is folded into the root flake's `packages.<system>` and `packages.<system>.catalog` through [`pkgs/default.nix`](./pkgs/default.nix).

See [`pkgs/README.md`](./pkgs/README.md) for the wrapper charter, the wrapper template, and pinning rules. That subdirectory is wrappers-only.

### Quick start

#### Build a skill derivation from the root flake

```bash
nix build github:nhooey/agent-skills-nixpkgs#agent-skill-blader-humanizer
nix build github:nhooey/agent-skills-nixpkgs#catalog
```

#### Declarative install via home-manager (with Nix Flakes)

```nix
{
  inputs = {
    agent-skills-nixpkgs.url = "github:nhooey/agent-skills-nixpkgs";
  };
  outputs = { agent-skills-nixpkgs, ... }: {
    homeConfigurations.<name> = home-manager.lib.homeManagerConfiguration {
      modules = [
        agent-skills-nixpkgs.homeManagerModules.default
        ({ pkgs, ... }: {
          programs.agent-skills = {
            enable = true;
            skills = [
              agent-skills-nixpkgs.packages.${pkgs.stdenv.hostPlatform.system}.agent-skill-blader-humanizer
            ];
          };
        })
      ];
    };
  };
}
```

The home-manager module symlinks every skill listed in `programs.agent-skills.skills` into `programs.agent-skills.target` (default `~/.claude/skills`).

## Category 2 — aggregated first-party repos (`sources/aggregated/`)

Unlike category 1, these are `nhooey` repos that **ship their own Nix flake**. `agent-skills-nixpkgs` aggregates them by merging each repo's `packages` / `legacyPackages` into its own outputs, so that

```bash
nix run github:nhooey/agent-skills-nixpkgs#<name>
```

works for any package any aggregated repo exposes. Name collisions are last-write-wins; rename in the source repo to disambiguate.

### Adding an aggregated repo

Every flake **input** that isn't listed in `infrastructureInputs` (the inputs that power this flake itself) is treated as a downstream repo to aggregate. To add one, declare a single input block. Because there are two flakes in play (see below), **the same input must be declared in both files, kept in sync**:

- [`flake.nix`](./flake.nix) — the root flake, which does the real aggregation.
- [`sources/aggregated/flake.nix`](./sources/aggregated/flake.nix) — a standalone `?dir=sources/aggregated` face.

```nix
# in BOTH flake.nix and sources/aggregated/flake.nix
<repo-name> = {
  url = "github:nhooey/<repo-name>";
  inputs.nixpkgs.follows = "nixpkgs";
  # Add `inputs.agent-skills-nix.follows = "agent-skills-nix";` only if the repo
  # depends on agent-skills-nix — it keeps every repo on one agent-skills-nix rev so
  # consumers don't see multiple agent-skills-nix nodes drift apart in their lock.
};
```

`nix-gstack` is an example of an aggregated input that does **not** follow `agent-skills-nix` (it doesn't depend on it); `coding-agent-skills`, `git-skills`, and `nix-skills` do.

After editing, run `nix flake lock` in each directory so both `flake.lock` files pin the new input.

Both locks must also pin each repo (and `agent-skills-nix`) at the same rev: the root's `checks.<system>.aggregated-subflake-in-sync` fails when the sub-flake declares a different repo set or has drifted.
The sub-flake's own `nix flake check` (`nix flake check ./sources/aggregated`) evaluates it as a dev-shell skills source against its own lock, and the root `nix flake check` runs the same check over the root's copy of the aggregated repos (`checks.<system>.aggregated-as-skills-source`).

### Bumping aggregated repos

Use `nix-flake-bump-cascade` to bump aggregated skill inputs across the root `flake.lock`, `sources/aggregated/flake.lock`, and downstream consumers such as `nur-packages`.
Update both locks in the same commit when bumping manually so `checks.<system>.aggregated-subflake-in-sync` stays green.

### Why the input is declared twice

The root flake never reads the sub-flake's `flake.nix`. It plain-`import`s `sources/aggregated/default.nix` and passes its own (much larger) input set. The sub-flake under `sources/aggregated/` exists only to give that subpath a standalone, buildable `?dir=sources/aggregated` face, so it re-declares the category-2 repos explicitly. Each flake therefore needs its own copy of the input.

The root uses plain `import` rather than `path:` / `?dir=` sub-flake inputs because Garnix's evaluator rejects `path:` flake inputs when this flake is consumed transitively (e.g. from `nur-packages`). The standalone sub-flakes remain on disk purely for direct `github:nhooey/agent-skills-nixpkgs?dir=<path>` consumption.

## Category 3 — combinations (`sources/combinations/`)

Curated unions of skills already provided by categories 1 and 2, built via `agent-skills-nix.lib.mkCombination` in `sources/combinations/<name>.nix`. Each combination is exposed under its own `combinations.<name>` output and is deliberately kept **out** of `packages.<sys>`. Other repos can import a combination directly, or use it as a `{ source = …; }` member of a larger combination.

[`sources/combinations/families.nix`](./sources/combinations/families.nix) holds one combination per repository family, each built on `base`:

| Combination                        | Adds to `base`                                                                                                  |
| ---------------------------------- | --------------------------------------------------------------------------------------------------------------- |
| `base`                             | `coding-agent-workflows`, `git-hygiene-and-workflows`, `github-pull-requests`, `nix-flakes`, `software-design-declarative-plan-graph` |
| `skill-collections`                | `skill-authoring`, `python-hygiene-functional-style`                                                            |
| `skill-packaging`                  | `skill-collections` (`nix-flakes` in `base` covers recursive input bumping)                                     |
| `nix-tooling`                      | `design-hygiene`, `update-changelog`                                                                            |
| `claude-code-tools`                | `design-hygiene`, `update-changelog`, `typescript-strict`, `typescript-hygiene-functional-style`                |
| `applications`                     | `design-hygiene`, `update-changelog`                                                                            |
| `browser-extensions-and-game-mods` | `design-hygiene`                                                                                                |
| `configuration`                    | `github-repo-policies`                                                                                          |
| `content`                          | —                                                                                                               |

A repository's skills dev shell takes its family's combination as its one source, and adds a source of its own only for a language or tool the rest of its family doesn't use.

Composable language layers sit beside the family combinations and omit `base` so a repository in any family can pair `combinations.<family>` with a language layer:

| Combination | Includes |
| --- | --- |
| `rust` | `rust-hygiene-functional-style` (`rust-skills`), `rust-skills` (`pkgs/leonardomso-rust-skills`), cherry-picked `rust-async-review`, `rust-workspace-setup`, `rust-error-handling`, `rust-testing-benches` (`pkgs/rust-dev-skills`), and cherry-picked `rust-build-times`, `rust-profiling`, `rust-sanitizers-miri`, `rust-async-internals`, `rust-debugging`, `rust-unsafe` (`pkgs/low-level-dev-skills`) |

`nix flake check` builds every combination (`checks.<system>.combination-<name>`), so a skill name a collection no longer has fails the check.

## Dev shell

`nix develop` enters the dev shell and reconciles the skills `.agents/skills.yaml` declares when `agent-skills-catalog-reconcile` is installed (or prints a sync hint otherwise). It carries these commands; `menu` lists them:

| Command        | What it does                                     |
|----------------|--------------------------------------------------|
| `check`        | Run `nix flake check`                            |
| `fmt`          | Format the tree with treefmt                     |
| `update-flake` | Update all flake inputs and rewrite `flake.lock` |

## How it relates to other repos

- **[`nhooey/agent-skills-nix`](https://github.com/nhooey/agent-skills-nix)** — the library. Provides `mkSkillFlake`, `mkAllSkillsFlake`, `mkAggregateSkillsFlake`, `mkCombination`, and `mkSkillsEnv`. Consumed by this repo and by the first-party content repos.
- **[`nhooey/nix-skills`](https://github.com/nhooey/nix-skills)** — first-party skill content the author maintains, using `mkAllSkillsFlake`. A good reference for authoring your own skills repo; `nix flake init -t github:nhooey/agent-skills-nixpkgs` scaffolds one.
- **`nhooey/agent-skills-nixpkgs`** (this repo) — aggregates all three categories above.
