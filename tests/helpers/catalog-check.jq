# Validates `catalog.json` against schema v1 and outputs each skill's relative
# path (one per line) so the caller can verify `SKILL.md` exists on disk.
def core_families:
  [
    "base",
    "skill-collections",
    "skill-packaging",
    "nix-tooling",
    "claude-code-tools",
    "applications",
    "browser-extensions-and-game-mods",
    "configuration",
    "content"
  ];

def assert_msg($cond; $msg):
  if $cond then . else error($msg) end;

assert_msg(.version == 1; "catalog check: expected version 1, got \(.version)")
| assert_msg((.catalog_url // null) == "github:nhooey/agent-skills-nixpkgs"; "catalog check: expected catalog_url github:nhooey/agent-skills-nixpkgs, got \(.catalog_url // null)")
| assert_msg(has("rev") and (.rev == null or ((.rev | type) == "string" and (.rev | length) > 0)); "catalog check: expected rev key to be a non-empty string or null")
| assert_msg((.skills | type) == "object" and (.skills | length) > 0; "catalog check: skills must be a non-empty object")
| assert_msg((.families | type) == "object" and (.families | length) > 0; "catalog check: families must be a non-empty object")
| . as $m
| ([ core_families[] | select((($m.families[.] // []) | length) == 0) ]) as $missing_core
| assert_msg(($missing_core | length) == 0; "catalog check: missing or empty core families: \($missing_core | join(", "))")
| ([ $m.families | to_entries[] | select((.value | unique | sort) != .value) | .key ]) as $unsorted_or_dup
| assert_msg(($unsorted_or_dup | length) == 0; "catalog check: unsorted or duplicate family lists: \($unsorted_or_dup | join(", "))")
| ([ $m.families | to_entries[] | .key as $f | .value[] | select(($m.skills | has(.)) | not) | "\($f):\(.)" ]) as $unknown_members
| assert_msg(($unknown_members | length) == 0; "catalog check: family members missing from skills: \($unknown_members | join(", "))")
| ([ $m.skills | to_entries[] | select(.value.path != "skills/\(.key)") | .key ]) as $invalid_paths
| assert_msg(($invalid_paths | length) == 0; "catalog check: unexpected skill paths: \($invalid_paths | join(", "))")
| ([ $m.skills | to_entries[] | select((.value.storePath | startswith($store_dir + "/")) | not) | .key ]) as $invalid_store_paths
| assert_msg(($invalid_store_paths | length) == 0; "catalog check: non-store storePaths: \($invalid_store_paths | join(", "))")
| ([ $m.skills | to_entries[] | select((.value | has("checkFragmentsPath")) != (.value | has("checkFragmentsStorePath"))) | .key ]) as $mismatched_cf_keys
| assert_msg(($mismatched_cf_keys | length) == 0; "catalog check: mismatched checkFragmentsPath/checkFragmentsStorePath keys: \($mismatched_cf_keys | join(", "))")
| ([ $m.skills | to_entries[] | select((.value | has("checkFragmentsPath")) and .value.checkFragmentsPath != "check-fragments/\(.key)") | .key ]) as $invalid_cf_paths
| assert_msg(($invalid_cf_paths | length) == 0; "catalog check: unexpected checkFragmentsPaths: \($invalid_cf_paths | join(", "))")
| ([ $m.skills | to_entries[] | select((.value | has("checkFragmentsStorePath")) and (((.value.checkFragmentsStorePath | type) != "string") or ((.value.checkFragmentsStorePath | startswith($store_dir + "/")) | not))) | .key ]) as $invalid_cf_store_paths
| assert_msg(($invalid_cf_store_paths | length) == 0; "catalog check: non-store checkFragmentsStorePaths: \($invalid_cf_store_paths | join(", "))")
| $m.skills | to_entries[] | "\(.key)\t\(.value.path)\t\(.value.checkFragmentsPath // "-")"
