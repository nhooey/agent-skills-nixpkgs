# Verifies that a flake.lock pins each skill repository at most once:
# no numeric-suffix copies (e.g. `coding-agent-skills_2`) and no two
# lock nodes resolving to the same owner/repo as a skill input.
{ lib }:
let
  repoKey =
    node:
    let
      locked = node.locked or { };
    in
    if locked ? owner && locked ? repo then
      "${locked.type or "github"}:${locked.owner}/${locked.repo}"
    else if locked ? url then
      "${locked.type or "url"}:${locked.url}"
    else
      null;

  isNumericSuffixOf =
    skillInputs: nodeName:
    builtins.any (
      inputName:
      let
        prefix = "${inputName}_";
        suffix = lib.removePrefix prefix nodeName;
      in
      lib.hasPrefix prefix nodeName && builtins.match "[0-9]+" suffix != null
    ) skillInputs;

  findDuplicateSkillRepos =
    { lock, skillInputs }:
    let
      nodes = builtins.removeAttrs lock.nodes [ "root" ];
      nodeNames = builtins.attrNames nodes;

      suffixNodes = builtins.filter (isNumericSuffixOf skillInputs) nodeNames;
      suffixProblems = map (n: "numeric-suffix skill repo node in lock: ${n}") suffixNodes;

      skillRepoKeys = lib.unique (
        builtins.filter (k: k != null) (
          map (
            inputName:
            let
              ref = lock.nodes.root.inputs.${inputName} or null;
            in
            if builtins.isString ref && nodes ? ${ref} then repoKey nodes.${ref} else null
          ) skillInputs
        )
      );

      nodesByKey = lib.foldl' (
        acc: name:
        let
          k = repoKey nodes.${name};
        in
        if k == null then acc else acc // { ${k} = (acc.${k} or [ ]) ++ [ name ]; }
      ) { } nodeNames;

      dupKeyProblems = lib.concatMap (
        k:
        let
          matching = nodesByKey.${k} or [ ];
        in
        lib.optional (
          builtins.length matching > 1
        ) "multiple lock nodes resolve to ${k}: ${lib.concatStringsSep ", " matching}"
      ) skillRepoKeys;
    in
    suffixProblems ++ dupKeyProblems;
in
{
  inherit findDuplicateSkillRepos;
}
