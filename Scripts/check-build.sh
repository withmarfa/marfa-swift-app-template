#!/usr/bin/env bash
# Holds a built app to what a build from a clone promises: no keychain access group, no update feed and no key unless
# the build was given them. Reads the app's signature and Info.plist, and changes nothing.
#
#   Scripts/check-build.sh <app> [expected keychain access group]
#
# With no group given, the app must claim no `keychain-access-groups` entitlement. With one, it must claim exactly that.
set -euo pipefail

app="${1:?app}" group="${2:-}"
[[ -d "${app}" ]] || { echo "check-build.sh: ${app} is not an app" >&2; exit 1; }
plist="${app}/Contents/Info.plist"
entitlements="$(codesign -d --entitlements - --xml "${app}" 2>/dev/null || true)"
problems=()

# codesign prints a line before the property list.
claimed=""
if [[ "${entitlements}" == *"<?xml"* ]]; then
  claimed="$(printf '<?xml%s' "${entitlements#*<?xml}" | /usr/bin/plutil -extract keychain-access-groups.0 raw -o - - 2>/dev/null || true)"
fi

if [[ -z "${group}" && -n "${claimed}" ]]; then
  problems+=("the app claims the keychain access group ${claimed} though none was given")
elif [[ -n "${group}" && "${claimed}" != "${group}" ]]; then
  problems+=("the app claims \"${claimed}\", not the keychain access group ${group}")
fi

if [[ -z "${group}" ]]; then
  for key in SUFeedURL SUPublicEDKey KeychainAccessGroup; do
    value="$(/usr/libexec/PlistBuddy -c "Print :${key}" "${plist}" 2>/dev/null || true)"
    [[ -z "${value}" ]] || problems+=("${key} is set, and a build from a clone sets none")
  done
fi

if ((${#problems[@]} > 0)); then
  printf 'check-build.sh: %s\n' "${problems[@]}" >&2
  exit 1
fi
echo "$(basename "${app}") carries what a build from a clone should."
