{
  description = "mattpocock — Claude Code engineering and productivity skills from mattpocock/skills (codebase-design, improve-codebase-architecture, tdd, grill-me, etc.).";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    agent-skills-nix = {
      url = "github:nhooey/agent-skills-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    mattpocock-skills-src = {
      url = "github:mattpocock/skills";
      flake = false;
    };
  };

  outputs =
    {
      nixpkgs,
      agent-skills-nix,
      mattpocock-skills-src,
      ...
    }:
    {
      inherit
        (import ./default.nix {
          inherit nixpkgs agent-skills-nix;
          src = mattpocock-skills-src;
        })
        packages
        ;
    };
}
