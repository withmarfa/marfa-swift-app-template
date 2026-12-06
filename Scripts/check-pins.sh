#!/usr/bin/env bash
# Holds the dependency pins to one version each. The connection package, the Xcode project (which the app target
# imports Marfa through) and the committed Package.resolved must name the same marfa-swift, and the update package
# and Package.resolved the same Sparkle.
#
#   Scripts/check-pins.sh
set -euo pipefail

cd "$(dirname "$0")/.."
resolved="$(ls ./*.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved)"
project="$(ls ./*.xcodeproj/project.pbxproj)"
problems=()

package_version() {
  sed -n "s|.*\"https://github.com/$1\", exact: \"\\([0-9.]*\\)\".*|\\1|p" "$2"
}

resolved_version() {
  jq -r --arg id "$1" '.pins[] | select(.identity == $id) | .state.version' "${resolved}"
}

check() {
  local what="$1" want="$2" got="$3"
  if [[ -z "${got}" ]]; then
    problems+=("${what}: no version found")
  elif [[ "${got}" != "${want}" ]]; then
    problems+=("${what}: ${got}, not ${want}")
  fi
}

marfa="$(package_version withmarfa/marfa-swift Packages/MarfaConnection/Package.swift)"
sparkle="$(package_version sparkle-project/Sparkle Packages/Updates/Package.swift)"
[[ -n "${marfa}" ]] || problems+=("Packages/MarfaConnection/Package.swift does not pin marfa-swift to an exact version")
[[ -n "${sparkle}" ]] || problems+=("Packages/Updates/Package.swift does not pin Sparkle to an exact version")

check "${project} (marfa-swift)" "${marfa}" \
  "$(awk '/repositoryURL = .*marfa-swift/ {found = 1} found && /version = / {gsub(/[;[:space:]]|version|=/, ""); print; exit}' "${project}")"
check "Package.resolved (marfa-swift)" "${marfa}" "$(resolved_version marfa-swift)"
check "Package.resolved (sparkle)" "${sparkle}" "$(resolved_version sparkle)"

if ((${#problems[@]} > 0)); then
  printf 'check-pins.sh: %s\n' "${problems[@]}" >&2
  exit 1
fi
echo "Pins agree: marfa-swift ${marfa}, Sparkle ${sparkle}."
