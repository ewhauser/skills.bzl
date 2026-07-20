#!/usr/bin/env bash

set -euo pipefail

runfiles_root="${TEST_SRCDIR}/${TEST_WORKSPACE}"
sync_script="${runfiles_root}/skills/private/sync_skills.sh"
verify_script="${runfiles_root}/skills/private/verify_sync.sh"
test_root="${TEST_TMPDIR}/sync-test"
workspace="${test_root}/workspace"
staged_tree="${test_root}/staged"
manifest="${test_root}/manifest.txt"
skill_dest="${workspace}/.agents/skills/example"

mkdir -p "${staged_tree}/example/agents" "${skill_dest}/agents/helper.txt"
printf '%s\n' 'upstream skill' > "${staged_tree}/example/SKILL.md"
printf '%s\n' 'upstream helper' > "${staged_tree}/example/agents/helper.txt"
printf '%s\n' 'old skill' > "${skill_dest}/SKILL.md"
printf '%s\n' 'repo build file' > "${skill_dest}/BUILD.bazel"
printf '%s\n' 'repo metadata' > "${skill_dest}/agents/openai.yaml"
printf '%s\n' 'stale type conflict' > "${skill_dest}/agents/helper.txt/stale.txt"
printf '%s\n' 'example' > "${manifest}"

BUILD_WORKSPACE_DIRECTORY="${workspace}" \
  "${sync_script}" "${staged_tree}" ".agents/skills" "${manifest}"

cmp "${staged_tree}/example/SKILL.md" "${skill_dest}/SKILL.md"
cmp "${staged_tree}/example/agents/helper.txt" "${skill_dest}/agents/helper.txt"
grep -qx 'repo build file' "${skill_dest}/BUILD.bazel"
grep -qx 'repo metadata' "${skill_dest}/agents/openai.yaml"

BUILD_WORKSPACE_DIRECTORY="${workspace}" \
  "${verify_script}" "${staged_tree}" ".agents/skills" "${manifest}" "//:skills.sync"

printf '%s\n' 'stale skill' > "${skill_dest}/SKILL.md"
if BUILD_WORKSPACE_DIRECTORY="${workspace}" \
  "${verify_script}" "${staged_tree}" ".agents/skills" "${manifest}" "//:skills.sync"; then
  echo "verification unexpectedly accepted stale managed content" >&2
  exit 1
fi
