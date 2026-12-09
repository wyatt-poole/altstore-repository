#!/usr/bin/env python3
"""Adds or updates the Planner entry in the repo's apps.json (the SideStore source).

Usage: update_source.py <apps.json> <version> <build> <download_url> <size_bytes>

Only the entry with bundleIdentifier com.wyattpoole.planner is touched. A rebuild of
the same version replaces that version's row instead of adding a duplicate. The newest 5
versions are listed, plus the rollback versions in KEEP.
"""
import datetime
import json
import sys

BUNDLE_ID = "com.wyattpoole.planner"
# Versions that are never trimmed from the list (rollback targets).
KEEP = {"2.3.0"}
ICON_URL = ("https://raw.githubusercontent.com/wyatt-poole/altstore-repository/main/"
            "apps/planner/App/Assets.xcassets/AppIcon.appiconset/AppIcon.png")


def main():
    path, version, build, url, size = sys.argv[1:6]
    size = int(size)
    today = datetime.date.today().isoformat()

    with open(path) as f:
        data = json.load(f)

    app = next((a for a in data["apps"] if a.get("bundleIdentifier") == BUNDLE_ID), None)
    if app is None:
        app = {"name": "Planner", "bundleIdentifier": BUNDLE_ID, "versions": []}
        data["apps"].append(app)

    # Fixed details (kept in sync on every build).
    app.update({
        "name": "Planner",
        "developerName": "Wyatt",
        "subtitle": "Native client for my planner",
        "localizedDescription": (
            "A native SwiftUI client for my planner. The plan itself is worked out on my "
            "server; the app shows it with native lists, swipes, drag to reorder and haptics. "
            "Set it up by opening your setup link."
        ),
        "iconURL": ICON_URL,
        "tintColor": "c8371e",
        "category": "productivity",
        "screenshots": [],
        "appPermissions": {"entitlements": [], "privacy": {}},
    })

    row = {
        "version": version,
        "buildVersion": build,
        "date": today,
        "localizedDescription": f"Planner {version} (build {build}).",
        "downloadURL": url,
        "size": size,
        "minOSVersion": "17.0",
    }
    versions = [v for v in app.get("versions", []) if v.get("version") != version]
    kept = [row] + versions[:4]
    # Rollback builds stay listed even once newer ones push them past the last 5,
    # so SideStore can always reinstall them (2.3.0 = the last build before the 2.4 look).
    for v in versions[4:]:
        if v.get("version") in KEEP:
            kept.append(v)
    app["versions"] = kept

    # Older AltStore clients read these top-level fields.
    app["version"] = version
    app["versionDate"] = today
    app["versionDescription"] = row["localizedDescription"]
    app["downloadURL"] = url
    app["size"] = size

    with open(path, "w") as f:
        json.dump(data, f, indent=2, ensure_ascii=False)
        f.write("\n")
    print(f"Planner {version} ({build}) -> {url}, {size} bytes")


if __name__ == "__main__":
    main()
