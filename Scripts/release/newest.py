#!/usr/bin/env python3
"""Says whether a tag may replace the stable download, which is the newest release's alone.

    newest.py <published feed> <tag>

prints `true` when no release in the feed is newer than the tag (or there is no feed yet), and `false` when one is, as
when someone reruns an old tag. A candidate has no stable download, so the answer for one is only about its number.
"""

from __future__ import annotations

import sys
import xml.etree.ElementTree as ET
from pathlib import Path

import appcast
import version


def is_newest(feed: ET.ElementTree | None, release: version.Release) -> bool:
    if feed is None:
        return True
    items = feed.getroot().find("channel").findall("item")
    releases = [appcast.item_build(item) for item in items if appcast.item_channel(item) == ""]
    return all(build <= release.build for build in releases)


def main(argv: list[str]) -> int:
    if len(argv) != 3:
        print("usage: newest.py <published feed> <tag>", file=sys.stderr)
        return 2
    try:
        release = version.parse(argv[2])
        path = Path(argv[1])
        feed = ET.parse(path) if path.exists() else None
    except (version.TagError, ET.ParseError) as error:
        print(f"::error::{error}", file=sys.stderr)
        return 1
    print("true" if is_newest(feed, release) else "false")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
