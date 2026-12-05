{
  description = "low-level-dev-skills — low-level Rust systems skills from mohitmishra786/low-level-dev-skills (build times, profiling, sanitizers/Miri, async internals, debugging, unsafe, FFI, no_std, cross-compilation).";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    agent-skills-nix = {
      url = "github:nhooey/agent-skills-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    low-level-dev-skills-src = {
      url = "github:mohitmishra786/low-level-dev-skills";
      flake = false;
    };
  };

  outputs =
    {
      nixpkgs,
      agent-skills-nix,
      low-level-dev-skills-src,
      ...
    }:
    {
      inherit
        (import ./default.nix {
          inherit nixpkgs agent-skills-nix;
          src = low-level-dev-skills-src;
        })
        packages
        ;
    };
}
