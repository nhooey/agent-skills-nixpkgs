# shellcheck shell=bash
# The build script of checks.combination-base-skills in flake.nix, which
# sets $installed to the base combination's env and $expected to
# tests/fixtures/combination-base-skills.txt.
: "${installed:?}" "${expected:?}" "${out:?}"
if [ -d "$installed/share/agent-skills" ]; then
  skills_dir="$installed/share/agent-skills"
else
  skills_dir="$installed/share/claude-skills"
fi
# shellcheck disable=SC2012 # skill folder names hold only letters, digits and hyphens
ls -1 "$skills_dir" |
  LC_ALL=C sort |
  diff --unified "$expected" - ||
  exit 1
touch "$out"
