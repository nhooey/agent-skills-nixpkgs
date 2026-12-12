{
  description = "web-design-guidelines — Web Interface Guidelines UI review checklist covering accessibility, focus states, forms, typography, layout, animation, and performance (wraps vercel-labs/agent-skills's skills/web-design-guidelines).";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    agent-skills-nix = {
      url = "github:nhooey/agent-skills-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    vercel-labs-agent-skills-src = {
      url = "github:vercel-labs/agent-skills";
      flake = false;
    };
  };

  outputs =
    {
      nixpkgs,
      agent-skills-nix,
      vercel-labs-agent-skills-src,
      ...
    }:
    {
      inherit
        (import ./default.nix {
          inherit nixpkgs agent-skills-nix;
          src = vercel-labs-agent-skills-src;
        })
        packages
        ;
    };
}
