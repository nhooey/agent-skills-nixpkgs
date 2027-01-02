# Builds one Claude.ai-layout ZIP per skill under $out/zips/<skill-name>.zip
# plus a deterministic $out/manifest.json mapping each skill name to its Nix
# store path/hash, relative ZIP path, ZIP filename, and ZIP SHA-256 hash.
#
# `skills` accepts either a list or an attrset of skill derivations (single- or
# multi-skill derivations exposing share/agent-skills/<name>/ or
# share/claude-skills/<name>/).
{
  pkgs,
  skills,
  name ? "claude-ai-skill-zips",
}:
let
  inherit (pkgs) lib;
  skillList =
    if builtins.isList skills then
      skills
    else if builtins.isAttrs skills then
      builtins.attrValues skills
    else
      throw "mkClaudeAiSkillZips: `skills` must be a list or attrset of derivations";
  nonDrvs = builtins.filter (x: !(lib.isDerivation x)) skillList;
in
assert lib.assertMsg (
  nonDrvs == [ ]
) "mkClaudeAiSkillZips: every entry in `skills` must be a derivation";
pkgs.runCommand name
  {
    nativeBuildInputs = [
      pkgs.babashka
      pkgs.libarchive
    ];
    passAsFile = [ "skillPaths" ];
    skillPaths = lib.concatMapStringsSep "\n" toString skillList;
    passthru = {
      inherit skills;
    };
  }
  ''
    bb ${./build-claude-ai-skill-zips.bb} \
      --out "$out" \
      --store-dir ${lib.escapeShellArg builtins.storeDir} \
      --skill-paths-file "$skillPathsPath"
  ''
