#!/usr/bin/env python3
"""Holds a provisioning profile, decoded to a property list, to the app it is for.

    check_profile.py <profile.plist> <bundle identifier> <team identifier> [keychain access group]

The profile must be for this team and this bundle identifier, and when a keychain access group is given, must allow that
group: by naming it, or by a wildcard of this team's that covers it. Prints each problem as an `::error::` line and exits
with status 1 when there is one. Compares text as it is, never as a pattern.
"""

from __future__ import annotations

import plistlib
import sys
from pathlib import Path


def problems(profile: dict, bundle_id: str, team: str, group: str | None) -> list[str]:
    found = []
    entitlements = profile.get("Entitlements", {})
    identifier = entitlements.get("com.apple.application-identifier", "")
    if identifier != f"{team}.{bundle_id}":
        found.append(f"The profile is for {identifier or 'no application'}, not {team}.{bundle_id}.")
    if team not in profile.get("TeamIdentifier", []):
        found.append("The profile is not for the release's team.")
    if group:
        if not group.startswith(f"{team}."):
            found.append("The keychain access group does not begin with the release's team identifier.")
        elif not allows(entitlements.get("keychain-access-groups", []), group, team):
            found.append("The profile does not allow the keychain access group.")
    return found


def allows(allowed: list[str], group: str, team: str) -> bool:
    for entry in allowed:
        if entry == group:
            return True
        # A wildcard ends the entry, and only this team's covers a group.
        if entry.endswith("*") and entry.startswith(f"{team}.") and group.startswith(entry[:-1]):
            return True
    return False


def main(argv: list[str]) -> int:
    if len(argv) not in (4, 5):
        print("usage: check_profile.py <profile.plist> <bundle identifier> <team identifier> [group]", file=sys.stderr)
        return 2
    profile = plistlib.loads(Path(argv[1]).read_bytes())
    found = problems(profile, argv[2], argv[3], argv[4] if len(argv) == 5 and argv[4] else None)
    for problem in found:
        print(f"::error::{problem}")
    return 1 if found else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
