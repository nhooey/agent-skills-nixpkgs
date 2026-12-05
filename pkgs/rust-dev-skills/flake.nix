{
  description = "rust-dev-skills — Rust engineering skills from saizul/rust-dev-skills (async review, borrow checker, workspace setup, error handling, testing/benches, unsafe review, lint/CI, dependency audit, crates publish).";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    agent-skills-nix = {
      url = "github:nhooey/agent-skills-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    rust-dev-skills-src = {
      url = "github:saizul/rust-dev-skills";
      flake = false;
    };
  };

  outputs =
    {
      nixpkgs,
      agent-skills-nix,
      rust-dev-skills-src,
      ...
    }:
    {
      inherit
        (import ./default.nix {
          inherit nixpkgs agent-skills-nix;
          src = rust-dev-skills-src;
        })
        packages
        ;
    };
}
