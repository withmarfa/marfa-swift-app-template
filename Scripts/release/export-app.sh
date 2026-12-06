#!/usr/bin/env bash
# Exports an archive as a Developer ID app, re-signed with the identity.
#
#   export-app.sh <archive path> <export folder>
#
# Reads APPLE_TEAM_ID. The identity is in the keychain on the search list (signing-keychain.sh). When
# PROVISIONING_PROFILE_NAME is set (fetch-profile.sh sets it), the export signs with that profile, which an app with a
# keychain access group needs; without it the app claims no entitlement that needs a profile.
set -euo pipefail

archive="${1:?archive path}" export_dir="${2:?export folder}"
: "${APPLE_TEAM_ID:?APPLE_TEAM_ID is not set}"
source "$(dirname "$0")/app-info.sh"

options="$(mktemp -d)/ExportOptions.plist"
profiles=""
if [ -n "${PROVISIONING_PROFILE_NAME:-}" ]; then
  profiles="<key>provisioningProfiles</key><dict><key>$APP_BUNDLE_ID</key><string>$PROVISIONING_PROFILE_NAME</string></dict>"
fi
cat >"$options" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>method</key><string>developer-id</string>
  <key>destination</key><string>export</string>
  <key>signingStyle</key><string>manual</string>
  <key>signingCertificate</key><string>Developer ID Application</string>
  <key>teamID</key><string>$APPLE_TEAM_ID</string>
  $profiles
</dict>
</plist>
PLIST
trap 'rm -rf "$(dirname "$options")"' EXIT

xcodebuild -exportArchive -quiet -archivePath "$archive" -exportPath "$export_dir" -exportOptionsPlist "$options"
test -d "$export_dir/$APP_PRODUCT.app"
