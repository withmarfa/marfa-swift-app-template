#!/usr/bin/env bash
# Fetches a provisioning profile by its identifier from the App Store Connect API and installs it, which an app with a
# keychain access group needs to be signed. Signs nothing and holds no profile in the repository.
#
#   fetch-profile.sh
#
# Reads PROVISIONING_PROFILE_ID, APPLE_NOTARY_KEY, APPLE_NOTARY_KEY_ID and APPLE_NOTARY_ISSUER_ID (the same App Store
# Connect API key that notarizes; its role must allow reading profiles). Appends PROVISIONING_PROFILE_NAME=<name> to
# $GITHUB_ENV for the steps after, and checks that the profile is a Developer ID profile for the app and is not expired.
set -euo pipefail

: "${PROVISIONING_PROFILE_ID:?PROVISIONING_PROFILE_ID is not set}"
: "${APPLE_NOTARY_KEY:?APPLE_NOTARY_KEY is not set}" "${APPLE_NOTARY_KEY_ID:?APPLE_NOTARY_KEY_ID is not set}"
: "${APPLE_NOTARY_ISSUER_ID:?APPLE_NOTARY_ISSUER_ID is not set}"
source "$(dirname "$0")/app-info.sh"

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

token=$(printf '%s\n' "$APPLE_NOTARY_KEY" | swift "$(dirname "$0")/asc-token.swift" "$APPLE_NOTARY_KEY_ID" "$APPLE_NOTARY_ISSUER_ID")
echo "::add-mask::$token"

status=$(curl --silent --show-error --retry 3 --retry-all-errors --config - \
  --output "$work/profile.json" --write-out '%{http_code}' \
  "https://api.appstoreconnect.apple.com/v1/profiles/$PROVISIONING_PROFILE_ID" <<CONFIG
header = "Authorization: Bearer $token"
CONFIG
)
if [ "$status" != 200 ]; then
  echo "::error::App Store Connect answered $status for the provisioning profile $PROVISIONING_PROFILE_ID."
  exit 1
fi

python3 - "$work/profile.json" "$work/profile.provisioningprofile" "$work/profile.txt" "$APP_BUNDLE_ID" <<'PY'
import base64
import datetime
import json
import sys

source, output, summary, bundle_id = sys.argv[1:]
attributes = json.load(open(source))["data"]["attributes"]
problems = []
if attributes.get("profileType") != "MAC_APP_DIRECT":
    problems.append(f"The profile is of type {attributes.get('profileType')}, not MAC_APP_DIRECT, a Developer ID profile.")
if attributes.get("profileState") != "ACTIVE":
    problems.append(f"The profile is {attributes.get('profileState')}, not ACTIVE.")
expires = datetime.datetime.fromisoformat(attributes["expirationDate"].replace("Z", "+00:00"))
if expires <= datetime.datetime.now(datetime.timezone.utc):
    problems.append(f"The profile expired on {attributes['expirationDate']}.")
if problems:
    for problem in problems:
        print(f"::error::{problem}")
    sys.exit(1)
open(output, "wb").write(base64.b64decode(attributes["profileContent"]))
open(summary, "w").write(f"{attributes['name']}\n{attributes['uuid']}\n")
PY

name=$(sed -n 1p "$work/profile.txt")
uuid=$(sed -n 2p "$work/profile.txt")
# The profile must be for this app: its application identifier ends with the bundle identifier.
security cms -D -i "$work/profile.provisioningprofile" >"$work/profile.plist"
identifier=$(/usr/libexec/PlistBuddy -c "Print :Entitlements:com.apple.application-identifier" "$work/profile.plist")
case "$identifier" in
  *."$APP_BUNDLE_ID") ;;
  *)
    echo "::error::The profile is for $identifier, not $APP_BUNDLE_ID."
    exit 1
    ;;
esac
if [ -n "${KEYCHAIN_ACCESS_GROUP:-}" ]; then
  groups=$(/usr/libexec/PlistBuddy -c "Print :Entitlements:keychain-access-groups" "$work/profile.plist")
  grep -Eq "^ *(${KEYCHAIN_ACCESS_GROUP}|[A-Z0-9]{10}\.\*)$" <<<"$groups" \
    || { echo "::error::The profile does not allow the keychain access group $KEYCHAIN_ACCESS_GROUP."; exit 1; }
fi

install_dir="$HOME/Library/MobileDevice/Provisioning Profiles"
mkdir -p "$install_dir"
cp "$work/profile.provisioningprofile" "$install_dir/$uuid.provisioningprofile"
echo "PROVISIONING_PROFILE_NAME=$name" >>"${GITHUB_ENV:-/dev/null}"
echo "Installed the provisioning profile \"$name\"."
