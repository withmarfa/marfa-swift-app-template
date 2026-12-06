#!/usr/bin/env bash
# The workflow expressions below are matched literally.
# shellcheck disable=SC2016
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
classifier="${root}/Scripts/ci-changes.sh"
failed=0

check() {
  if [[ "$2" == "$3" ]]; then
    echo "ok: $1"
  else
    echo "FAIL: $1: expected $3, got $2"
    failed=1
  fi
}

runs() {
  local what="$1" want="$2"
  shift 2
  if (($# == 0)); then
    check "${what}" "$(: | "${classifier}" -)" "${want}"
  else
    check "${what}" "$(printf '%s\0' "$@" | "${classifier}" -)" "${want}"
  fi
}

runs "the README" false README.md
runs "documentation and the licence" false AGENTS.md LICENSE
runs "a README in a subfolder" false Packages/Updates/README.md
runs "a pull request template" false .github/PULL_REQUEST_TEMPLATE.md
runs "Dependabot's settings" false .github/dependabot.yml
runs "an issue template" false .github/ISSUE_TEMPLATE/bug.yml
runs "agent settings" false .claude/settings.json
runs "Codex's settings" false .codex/config.toml
runs "a Git hook" false .githooks/pre-push
runs "a fixture under agent files, which a test could read" true .claude/skills/x/fixtures/input.json
runs "a workflow" true .github/workflows/ci.yml
runs "the release workflow" true .github/workflows/release.yml
runs "the description check's workflow, which its test reads" true .github/workflows/pr-description.yml
runs "the classifier" true Scripts/ci-changes.sh
runs "a release script" true Scripts/release/archive.sh
runs "a release test fixture" true Scripts/release/fixtures/feed-existing.xml
runs "an app source" true App/AppRoot.swift
runs "a package source" true Packages/Updates/Sources/Updates/AppUpdater.swift
runs "a build setting" true Config/Base.xcconfig
runs "the project" true MarfaApp.xcodeproj/project.pbxproj
runs "an entitlements file" true App/Entitlements/Plain.entitlements
runs "a path no rule names" true Tools/new.swift
runs "documentation beside Swift" true README.md App/AppRoot.swift
runs "an empty change" true

workflow="${root}/.github/workflows/ci.yml"
validate_if="$(sed -n '/^  validate:$/,/^    runs-on:/p' "${workflow}")"
check "Build and test runs when the classification failed, or says it can be affected" \
  "$(grep -cF "&& (needs.changes.result != 'success' || needs.changes.outputs.validate != 'false')" <<<"${validate_if}")" 1

exit "${failed}"
