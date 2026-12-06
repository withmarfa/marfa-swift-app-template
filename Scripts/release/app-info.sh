#!/usr/bin/env bash
# Reads the app's names from Config/Base.xcconfig, the one place that holds them, so no release script spells them.
#
#   source Scripts/release/app-info.sh
#
# Sets APP_PRODUCT (PRODUCT_NAME, which names the app bundle, the project and the scheme), APP_DISPLAY_NAME and
# APP_BUNDLE_ID. Run on its own, it prints them as KEY=value lines.

_app_info_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"

_app_info_read() {
  local value
  value=$(sed -n "s/^$1 *= *//p" "$_app_info_root/Config/Base.xcconfig" | head -1 | sed 's/[[:space:]]*$//')
  if [ -z "$value" ]; then
    echo "::error::Config/Base.xcconfig sets no $1." >&2
    return 1
  fi
  printf '%s' "$value"
}

APP_PRODUCT=$(_app_info_read PRODUCT_NAME)
APP_DISPLAY_NAME=$(_app_info_read APP_DISPLAY_NAME)
APP_BUNDLE_ID=$(_app_info_read PRODUCT_BUNDLE_IDENTIFIER)

if [ "${BASH_SOURCE[0]}" = "$0" ]; then
  printf 'APP_PRODUCT=%s\nAPP_DISPLAY_NAME=%s\nAPP_BUNDLE_ID=%s\n' "$APP_PRODUCT" "$APP_DISPLAY_NAME" "$APP_BUNDLE_ID"
fi
