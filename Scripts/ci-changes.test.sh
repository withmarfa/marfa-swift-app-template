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
runs "the setup script and its test, which the Linux job runs" false Scripts/setup Scripts/test_setup.py
runs "documentation beside Swift" true README.md App/AppRoot.swift
runs "an empty change" true

releases() {
  local what="$1" want="$2"
  shift 2
  if (($# == 0)); then
    check "${what}" "$(: | "${classifier}" - release)" "${want}"
  else
    check "${what}" "$(printf '%s\0' "$@" | "${classifier}" - release)" "${want}"
  fi
}

releases "the release workflow starts the release check" true .github/workflows/release.yml
releases "the CI workflow, which runs the release check, starts it" true .github/workflows/ci.yml
releases "a release script" true Scripts/release/verify-app.sh
releases "a release fixture" true Scripts/release/fixtures/feed-existing.xml
releases "a build setting" true Config/Base.xcconfig
releases "the app's Info.plist" true App/Info.plist
releases "an app source leaves the release check out" false App/AppRoot.swift
releases "a package source leaves it out" false Packages/Updates/Sources/Updates/AppUpdater.swift
releases "the project file leaves it out" false MarfaApp.xcodeproj/project.pbxproj
releases "documentation leaves it out" false README.md
releases "a mix with one release path starts it" true README.md Scripts/release/archive.sh
releases "an empty change cannot be told from an unread one" true

# The whole script on a pull request: both answers come from one diff.
scratch="$(mktemp -d)"
trap 'rm -rf "${scratch}"' EXIT
git -C "${scratch}" init -q
git -C "${scratch}" config user.email test@example.invalid
git -C "${scratch}" config user.name test
mkdir -p "${scratch}/App" "${scratch}/Scripts/release"
echo a >"${scratch}/App/A.swift"
git -C "${scratch}" add -A
git -C "${scratch}" commit -q -m base
base="$(git -C "${scratch}" rev-parse HEAD)"

pull_request() {
  git -C "${scratch}" add -A
  git -C "${scratch}" commit -q -m change
  (
    cd "${scratch}"
    : >"${scratch}/output"
    GITHUB_EVENT_NAME=pull_request BASE="${base}" HEAD="$(git rev-parse HEAD)" GITHUB_OUTPUT="${scratch}/output" "${classifier}" >/dev/null
    paste -sd' ' "${scratch}/output"
  )
}

echo b >"${scratch}/App/A.swift"
check "a pull request that changes only app code builds but skips the release check" "$(pull_request)" "validate=true release=false"
echo c >"${scratch}/Scripts/release/verify-app.sh"
check "a pull request that changes a release script does both" "$(pull_request)" "validate=true release=true"
git -C "${scratch}" reset -q --hard "${base}"
echo docs >"${scratch}/README.md"
check "a pull request that changes only documentation does neither" "$(pull_request)" "validate=false release=false"

workflow="${root}/.github/workflows/ci.yml"
validate_if="$(sed -n '/^  validate:$/,/^    runs-on:/p' "${workflow}")"
check "Build and test runs when the classification failed, or says it can be affected" \
  "$(grep -cF "&& (needs.changes.result != 'success' || needs.changes.outputs.validate != 'false')" <<<"${validate_if}")" 1

check "The release tests, the ad hoc archive and its verification wait for a release path" \
  "$(grep -cF "if: \${{ needs.changes.outputs.release != 'false' }}" "${workflow}")" 3
check "A dry run is made on demand only, so the release workflow starts on no pull request" \
  "$(grep -c '^  pull_request:' "${root}/.github/workflows/release.yml" || true)" 0
check "The release workflow still starts on a tag and on demand" \
  "$(grep -cE "^  (push|workflow_dispatch):" "${root}/.github/workflows/release.yml")" 2

exit "${failed}"
