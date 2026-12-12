# Vendored module for vercel-labs/agent-skills's web-design-guidelines skill (the skills/web-design-guidelines subdir).
# The single-skill contract is shared via ../mk-simple-vendored.nix; see
# pkgs/default.nix for how the category fold consumes it and ./flake.nix for
# the standalone `?dir=pkgs/web-design-guidelines` face.
{
  nixpkgs,
  agent-skills-nix,
  src,
}:
import ../mk-simple-vendored.nix {
  inherit nixpkgs agent-skills-nix src;
  skillName = "web-design-guidelines";
  owner = "vercel-labs";
  srcSubpath = "skills/web-design-guidelines";
}
