{
  description = "leonardomso-rust-skills — Rust rules for writing, reviewing, and refactoring Rust code (wraps leonardomso/rust-skills).";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    agent-skills-nix = {
      url = "github:nhooey/agent-skills-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    leonardomso-rust-skills-src = {
      url = "github:leonardomso/rust-skills";
      flake = false;
    };
  };

  outputs =
    {
      nixpkgs,
      agent-skills-nix,
      leonardomso-rust-skills-src,
      ...
    }:
    {
      inherit
        (import ./default.nix {
          inherit nixpkgs agent-skills-nix;
          src = leonardomso-rust-skills-src;
        })
        packages
        ;
    };
}
