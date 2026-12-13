if command -v agent-skills-catalog-reconcile >/dev/null 2>&1 &&
  [ -f "${XDG_DATA_HOME:-$HOME/.local/share}/agent-skills-catalog/catalog.json" ]; then
  agent-skills-catalog-reconcile --no-fetch --quiet
elif [ ! -f .agents/skills/.agent-skills-catalog-state.json ]; then
  cat >&2 <<'EOF'
hint: project AI skills are declared in .agents/skills.yaml
hint: run `nix run github:nhooey/agent-skills-nix#reconcile` to sync them
EOF
fi
