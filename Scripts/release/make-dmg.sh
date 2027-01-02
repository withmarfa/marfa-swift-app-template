#!/usr/bin/env bash
# Makes the disk image: the app beside a link to Applications, on APFS with lzfse compression as Sparkle recommends.
#
#   make-dmg.sh <app> <output .dmg>
set -euo pipefail

app="${1:?app}" dmg="${2:?output disk image}"
source "$(dirname "$0")/app-info.sh"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

mkdir "$work/image"
# ditto keeps the app's signature, extended attributes and stapled ticket as they are.
ditto "$app" "$work/image/$APP_PRODUCT.app"
ln -s /Applications "$work/image/Applications"
rm -f "$dmg"
# hdiutil sizes an image by the blocks its files take on disk, and a file copied a moment ago can show fewer than its
# length needs: "No space left on device" (macOS 27.3.1). Compression makes the spare room free.
length=$(find "$work/image" -type f -exec stat -f %z {} + | awk '{total += $1} END {printf "%.0f", total / 1048576}')
hdiutil create -volname "$APP_DISPLAY_NAME" -size "$((length + length / 10 + 40))m" -srcfolder "$work/image" -fs APFS \
  -format ULFO -ov "$dmg" >/dev/null
hdiutil verify "$dmg" >/dev/null
echo "Made $(basename "$dmg")."
