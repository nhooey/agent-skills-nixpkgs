# agent-skills-nixpkgs

A Nix aggregator for [Claude Code Agent Skills](https://docs.claude.com/), packaged across three categories:

1. **Vendored third-party skills** (`pkgs/`) — upstream repos that don't ship a Nix flake, wrapped here.
2. **Aggregated first-party repos** (`pkgs/aggregated.nix`) — `nhooey` repos that ship their own flake, merged in.
3. **Combinations** (`pkgs/combinations/`) — curated unions of skills already provided by (1) and (2).

The build/install/uninstall/preview/reap logic lives in [`nhooey/agent-skills-nix`](https://github.com/nhooey/agent-skills-nix); this repo wires it together.

## Category 1 — vendored third-party wrappers (`pkgs/`)

Each subdirectory under `pkgs/` is a thin Nix wrapper (`default.nix`) that:

- Consumes a third-party GitHub source pinned in `npins/sources.json`.
- Delegates the skill build to `agent-skills-nix` via `lib.mkSkillFlake` or `lib.mkAllSkillsFlake`.
- Is folded into the root flake's `packages.<system>` and `packages.<system>.catalog` through [`pkgs/default.nix`](./pkgs/default.nix).

See [`pkgs/README.md`](./pkgs/README.md) for the wrapper charter, the wrapper template, and pinning rules. That subdirectory is wrappers-only.

### Quick start

#### Build a skill derivation from the root flake

```bash
nix build github:nhooey/agent-skills-nixpkgs#agent-skill-blader-humanizer
nix build github:nhooey/agent-skills-nixpkgs#catalog
```

#### Declarative install via `agent-skills-nix`

Use `agent-skills-nix` to install skills declaratively with Home Manager (`homeManagerModules.default` and `programs.agent-skills-nix`) or project-local manifests (`.agents/skills.yaml` with `homeManagerModules.skills-catalog`).

```nix
{
  inputs = {
    agent-skills-nix.url = "github:nhooey/agent-skills-nix";
    agent-skills-nixpkgs.url = "github:nhooey/agent-skills-nixpkgs";
  };
  outputs = { agent-skills-nix, agent-skills-nixpkgs, ... }: {
    homeConfigurations.<name> = home-manager.lib.homeManagerConfiguration {
      modules = [
        agent-skills-nix.homeManagerModules.default
        ({ pkgs, ... }: {
          programs.agent-skills-nix = {
            enable = true;
            scope = "personal";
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

See [`nhooey/agent-skills-nix`](https://github.com/nhooey/agent-skills-nix) for the full `programs.agent-skills-nix` module options and `.agents/skills.yaml` workflow.

## Category 2 — aggregated first-party repos (`pkgs/aggregated.nix`)

Unlike category 1, these are `nhooey` repos that **ship their own Nix flake**. `agent-skills-nixpkgs` aggregates them by merging each repo's `packages` / `legacyPackages` into its own outputs, so that

```bash
nix run github:nhooey/agent-skills-nixpkgs#<name>
```

works for any package any aggregated repo exposes. Name collisions are last-write-wins; rename in the source repo to disambiguate.

### Adding an aggregated repo

Every flake **input** that isn't listed in `infrastructureInputs` (the inputs that power this flake itself) is treated as a downstream repo to aggregate.
To add one, declare a single input block in [`flake.nix`](./flake.nix):

```nix
<repo-name> = {
  url = "github:nhooey/<repo-name>";
  inputs.nixpkgs.follows = "nixpkgs";
  # Add `inputs.agent-skills-nix.follows = "agent-skills-nix";` only if the repo
  # depends on agent-skills-nix — it keeps every repo on one agent-skills-nix rev so
  # consumers don't see multiple agent-skills-nix nodes drift apart in their lock.
};
```

Every current aggregated input — including `gstack-nix`, `coding-agent-skills`, `git-skills`, and `nix-skills` — follows `agent-skills-nix`; omit `inputs.agent-skills-nix.follows` only for a repo that does not depend on it.

After editing, run `nix flake lock` at the repo root so `flake.lock` pins the new input.
`nix flake check` evaluates the aggregated repos as a dev-shell skills source (`checks.<system>.aggregated-as-skills-source`).

### Bumping aggregated repos

Use `nix-flake-bump-cascade` to bump aggregated skill inputs across `flake.lock` and downstream consumers such as `nur-packages`.

## Category 3 — combinations (`pkgs/combinations/`)

Curated unions of skills already provided by categories 1 and 2, built via `agent-skills-nix.lib.mkCombination` in `pkgs/combinations/<name>.nix`.
Each combination is exposed under its own `combinations.<name>` output and is deliberately kept **out** of `packages.<sys>`.
Other repos can import a combination directly, or use it as a `{ source = …; }` member of a larger combination.

[`pkgs/combinations/families.nix`](./pkgs/combinations/families.nix) holds one combination per repository family, each built on `base`:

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

| Command          | What it does                                                |
| ---------------- | ----------------------------------------------------------- |
| `check`          | Run `nix flake check`                                       |
| `fmt`            | Format the tree with treefmt                                |
| `update-flake`   | Update all flake inputs and rewrite `flake.lock`            |
| `update-sources` | Update vendored third-party sources in `npins/sources.json` |

## How it relates to other repos

- **[`nhooey/agent-skills-nix`](https://github.com/nhooey/agent-skills-nix)** — the library. Provides `mkSkillFlake`, `mkAllSkillsFlake`, `mkAggregateSkillsFlake`, `mkCombination`, and `mkSkillsEnv`. Consumed by this repo and by the first-party content repos.
- **[`nhooey/nix-skills`](https://github.com/nhooey/nix-skills)** — first-party skill content the author maintains, using `mkAllSkillsFlake`. A good reference for authoring your own skills repo.
- **`nhooey/agent-skills-nixpkgs`** (this repo) — aggregates all three categories above.
