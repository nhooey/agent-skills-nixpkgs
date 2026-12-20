# The locked source of each vendored skill, keyed by its pkgs/<name>
# directory, from `npins/sources.json` (imported via `./npins`). It must name
# every pkgs/<name>/ directory: default.nix forces `srcs.<name>` for each one
# it discovers.
pins: {
  caveman = pins.caveman-src;
  "clojure-skills" = pins.clojure-skills-src;
  daymade = pins.daymade-skills-src;
  humanizer = pins.humanizer-src;
  "leonardomso-rust-skills" = pins.leonardomso-rust-skills-src;
  "low-level-dev-skills" = pins.low-level-dev-skills-src;
  malli = pins.clojure-malli-skill-src;
  mattpocock = pins.mattpocock-skills-src;
  "opinionated-software-engineering" = pins.opinionated-claude-skills-src;
  pstack = pins.cursor-plugins-src;
  "shadow-cljs" = pins.clojure-shadow-cljs-skill-src;
  "rust-best-practices" = pins.apollographql-skills-src;
  "rust-dev-skills" = pins.rust-dev-skills-src;
  "skill-creator" = pins.anthropics-skills-src;
  superpowers = pins.superpowers-src;
  "tla-check" = pins.younes-io-agent-skills-src;
  "typescript-strict" = pins.citypaul-dotfiles-src;
  trailofbits = pins.trailofbits-skills-src;
  "update-changelog" = pins.agent-stuff-src;
  "web-design-guidelines" = pins.vercel-labs-agent-skills-src;
}
