#!/usr/bin/env python3
"""Writes the AltStore source for a built app. AltStore compares the permissions with the .ipa, so they are read from the app.

Usage: python3 scripts/source.py <app> <ipa> <output.json>
"""
import datetime
import json
import plistlib
import sys
from pathlib import Path

REPO = "https://github.com/Zapeman02/memory-restorer"
ICON = "https://raw.githubusercontent.com/Zapeman02/memory-restorer/main/docs/icon.png"
DESCRIPTION = """Move your Snapchat Memories to your iPhone, with text, date and place put back.

Everything happens on your phone. Your photos are never uploaded anywhere.

Not made by, connected to or approved by Snap Inc."""


def main():
    app, ipa, output = map(Path, sys.argv[1:])
    info = plistlib.loads((app / "Info.plist").read_bytes())
    version = info["CFBundleShortVersionString"]
    source = {
        "name": "Memory Restorer",
        "subtitle": "Your Snapchat Memories on your iPhone",
        "iconURL": ICON,
        "website": REPO,
        "apps": [{
            "name": info["CFBundleDisplayName"],
            "bundleIdentifier": info["CFBundleIdentifier"],
            "developerName": "Kasper Back",
            "subtitle": "Your Snapchat Memories on your iPhone",
            "localizedDescription": DESCRIPTION,
            "iconURL": ICON,
            "category": "photo-video",
            "versions": [{
                "version": version,
                "buildVersion": info["CFBundleVersion"],
                "date": datetime.date.today().isoformat(),
                "localizedDescription": f"{REPO}/releases/tag/v{version}",
                "downloadURL": f"{REPO}/releases/download/v{version}/{ipa.name}",
                "size": ipa.stat().st_size,
                "minOSVersion": info["MinimumOSVersion"],
            }],
            "appPermissions": {
                "entitlements": [],
                "privacy": {key: text for key, text in info.items() if key.endswith("UsageDescription")},
            },
        }],
    }
    output.write_text(json.dumps(source, indent=2, ensure_ascii=False) + "\n")
    print(f"AltStore source for {version} written to {output}")


if __name__ == "__main__":
    main()
