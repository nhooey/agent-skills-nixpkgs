---
state: proposed
needs: [export-building-block-combinations]
---

# Hand-written dev shells adopt combinations

## Observed state

Four active repositories predate the family combinations and maintain hand-written skill dev shells: `chrome-extension-declarative-tab-groups`, `nix-devshell-cached-exports`, `git-worktree-manager`, and one private application repository.
`git-worktree-manager` still points at the old `skills-git` and `skills-nix` repositories, and the private application repository uses `sources/aggregated` with 11 superpowers skills.

## Desired state

Each of the 4 repositories (as agreed) declares its skills through a family combination plus any needed building blocks (including `development-workflow` for the private application repository).

## Transition

- Migrate each agreed repository's hand-written dev shell to a family combination plus building blocks and update its lock file.
