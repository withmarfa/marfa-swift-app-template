#!/usr/bin/env bash
# Whether a change can affect `Build and test`, and whether it can affect the release.
#
#   Scripts/ci-changes.sh                    # in CI: writes validate=true|false and release=true|false to GITHUB_OUTPUT
#   Scripts/ci-changes.sh - [validate|release]   # prints that answer for NUL-separated paths on stdin (default validate)
#
# `release` is true for what the release workflow reads: the workflow itself, `Scripts/release/`, `Config/` and
# `App/Info.plist`. `Build and test` archives Release ad hoc and verifies the app only then.
#
# A push to main is classified only when the commit before it had a green `ci.yml` run, so a commit
# that touches nothing the job reads never shows green on top of one that was red or unchecked.
set -euo pipefail

affects() {
  case "$1" in
    Scripts/ci-changes.sh | .github/workflows/*) return 0 ;;
    .github/*) return 1 ;;
    fixtures/* | */fixtures/*) return 0 ;;
    *.md | LICENSE | .claude/* | .codex/* | .githooks/*) return 1 ;;
    Scripts/setup | Scripts/test_setup.py) return 1 ;;
    *) return 0 ;;
  esac
}

releases() {
  case "$1" in
    .github/workflows/release.yml | .github/workflows/ci.yml | Scripts/ci-changes.sh | Scripts/release/* | Config/* | App/Info.plist) return 0 ;;
    *) return 1 ;;
  esac
}

# answer <affects|releases>: true when any path read from stdin satisfies the predicate.
answer() {
  local predicate="$1" path seen=false
  while IFS= read -r -d '' path; do
    seen=true
    if "${predicate}" "${path}"; then
      echo true
      return
    fi
  done
  # An empty diff cannot be told apart from an unread one.
  if [[ "${seen}" == true ]]; then echo false; else echo true; fi
}

previous_green() {
  local count
  count="$(gh api "repos/${GITHUB_REPOSITORY}/actions/workflows/ci.yml/runs?head_sha=${BASE}&event=push&branch=main&status=success&per_page=1" --jq .total_count)" || return 1
  [[ "${count}" =~ ^[0-9]+$ ]] && ((count > 0))
}

# Prints the validate answer, then the release answer.
classify() {
  local list
  [[ "${BASE:-}" =~ ^[0-9a-f]{40}$ && "${HEAD:-}" =~ ^[0-9a-f]{40}$ ]] || return 1
  if [[ "${GITHUB_EVENT_NAME}" == push ]]; then
    git merge-base --is-ancestor "${BASE}" "${HEAD}" || return 1
    previous_green || return 1
  fi
  list="$(mktemp)"
  if git diff --name-only --no-renames -z "${BASE}...${HEAD}" -- >"${list}"; then
    answer affects <"${list}"
    answer releases <"${list}"
    rm -f "${list}"
  else
    rm -f "${list}"
    return 1
  fi
}

if [[ "${1:-}" == - ]]; then
  case "${2:-validate}" in
    validate) answer affects ;;
    release) answer releases ;;
    *) echo "usage: ci-changes.sh - [validate|release]" >&2; exit 2 ;;
  esac
  exit
fi

validate=true release=true
case "${GITHUB_EVENT_NAME:-}" in
  pull_request | push)
    if answers="$(classify)"; then
      validate="$(sed -n 1p <<<"${answers}")"
      release="$(sed -n 2p <<<"${answers}")"
    else
      echo "Could not classify the change; running the job."
    fi
    ;;
esac
echo "validate=${validate}"
echo "release=${release}"
{
  echo "validate=${validate}"
  echo "release=${release}"
} >>"${GITHUB_OUTPUT:-/dev/null}"
