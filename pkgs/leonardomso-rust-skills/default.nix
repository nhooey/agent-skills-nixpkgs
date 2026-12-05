# Vendored module for leonardomso/rust-skills (root SKILL.md + rules/ + references/).
# The single-skill contract is shared via ../mk-simple-vendored.nix; see
# pkgs/default.nix for how the category fold consumes it and ./flake.nix for
# the standalone `?dir=pkgs/leonardomso-rust-skills` face.
{
  nixpkgs,
  agent-skills-nix,
  src,
}:
import ../mk-simple-vendored.nix {
  inherit nixpkgs agent-skills-nix src;
  skillName = "rust-skills";
  owner = "leonardomso";
  extraDirs = [
    "rules"
    "references"
  ];
  licenseFile = "LICENSE";
}
