# Verifies lib/mk-claude-ai-skill-zips.nix and the default claude-ai-skill-zips
# package: ZIP layout (<skill-name>/SKILL.md at root, sibling files, symlink
# dereferencing, normalized timestamps/modes), manifest schema & determinism
# (list vs attrset, input reordering), incremental change detection (updating
# one skill leaves unchanged skills identical), and the curated default set.
{
  pkgs,
  claudeAiSkillZips,
}:
let
  mkClaudeAiSkillZips = import ../../lib/mk-claude-ai-skill-zips.nix;

  linkedGuide = pkgs.writeText "guide.md" "linked guide\n";

  mkAlpha =
    version:
    pkgs.runCommand "fake-skill-alpha-${version}" { } ''
      mkdir -p $out/share/agent-skills/alpha/references $out/share/agent-skills/alpha/scripts
      printf 'alpha %s\n' ${pkgs.lib.escapeShellArg version} > $out/share/agent-skills/alpha/SKILL.md
      ln -s ${linkedGuide} $out/share/agent-skills/alpha/references/guide.md
      printf '#!/bin/sh\necho ok\n' > $out/share/agent-skills/alpha/scripts/run.sh
      chmod +x $out/share/agent-skills/alpha/scripts/run.sh
      echo stray > $out/share/agent-skills/README
    '';

  alphaV1 = mkAlpha "v1";
  alphaV2 = mkAlpha "v2";

  # Legacy share/claude-skills layout.
  betaV1 = pkgs.runCommand "fake-skill-beta-v1" { } ''
    mkdir -p $out/share/claude-skills/beta
    printf 'beta v1\n' > $out/share/claude-skills/beta/SKILL.md
  '';

  gammaV1 = pkgs.runCommand "fake-skill-gamma-v1" { } ''
    mkdir -p $out/share/agent-skills/gamma
    printf 'gamma v1\n' > $out/share/agent-skills/gamma/SKILL.md
  '';

  # Multi-skill env derivation with symlinked skill folders (like mkCombination).
  envV1 = pkgs.runCommand "fake-skill-env-v1" { } ''
    mkdir -p $out/share/agent-skills
    ln -s ${alphaV1}/share/agent-skills/alpha $out/share/agent-skills/alpha
    ln -s ${gammaV1}/share/agent-skills/gamma $out/share/agent-skills/gamma
  '';

  envV2 = pkgs.runCommand "fake-skill-env-v2" { } ''
    mkdir -p $out/share/agent-skills
    ln -s ${alphaV2}/share/agent-skills/alpha $out/share/agent-skills/alpha
    ln -s ${gammaV1}/share/agent-skills/gamma $out/share/agent-skills/gamma
  '';

  v1List = mkClaudeAiSkillZips {
    inherit pkgs;
    name = "claude-ai-zips-v1-list";
    skills = [
      envV1
      betaV1
    ];
  };

  v1Attrset = mkClaudeAiSkillZips {
    inherit pkgs;
    name = "claude-ai-zips-v1-attrset";
    skills = {
      beta = betaV1;
      env = envV1;
    };
  };

  v1Reversed = mkClaudeAiSkillZips {
    inherit pkgs;
    name = "claude-ai-zips-v1-reversed";
    skills = [
      betaV1
      envV1
    ];
  };

  v2List = mkClaudeAiSkillZips {
    inherit pkgs;
    name = "claude-ai-zips-v2-list";
    skills = [
      envV2
      betaV1
    ];
  };
in
pkgs.runCommand "claude-ai-skill-zips-test"
  {
    nativeBuildInputs = [
      pkgs.babashka
      pkgs.unzip
    ];
  }
  ''
    bb ${../helpers/verify-claude-ai-skill-zips.bb} \
      --v1-list ${v1List} \
      --v1-attrset ${v1Attrset} \
      --v1-reversed ${v1Reversed} \
      --v2-list ${v2List} \
      --default-pkg ${claudeAiSkillZips}
    touch $out
  ''
