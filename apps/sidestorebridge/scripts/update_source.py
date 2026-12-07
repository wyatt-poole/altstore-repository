#!/usr/bin/env python3
"""Adds or updates the SideStoreBridge entry in the repo's apps.json (the SideStore source).

Usage: update_source.py <apps.json> <version> <build> <download_url> <size_bytes>

Only the entry with bundleIdentifier com.wyattpoole.sidestorebridge is touched. A rebuild of
the same version replaces that version's row instead of adding a duplicate.
"""
import datetime
import json
import sys

BUNDLE_ID = "com.wyattpoole.sidestorebridge"
ICON_URL = ("https://raw.githubusercontent.com/wyatt-poole/altstore-repository/main/"
            "apps/sidestorebridge/App/Assets.xcassets/AppIcon.appiconset/icon-1024.png")


def main():
    path, version, build, url, size = sys.argv[1:6]
    size = int(size)
    today = datetime.date.today().isoformat()

    with open(path) as f:
        data = json.load(f)

    app = next((a for a in data["apps"] if a.get("bundleIdentifier") == BUNDLE_ID), None)
    if app is None:
        app = {"name": "SideStoreBridge", "bundleIdentifier": BUNDLE_ID, "versions": []}
        data["apps"].append(app)

    # Fixed details (kept in sync on every build).
    app.update({
        "name": "SideStoreBridge",
        "developerName": "Wyatt",
        "subtitle": "Tap IPA and source links, open straight in SideStore",
        "localizedDescription": (
            "Tap an .ipa, AltSource .json or altstore:// link in Safari and it opens straight in "
            "SideStore: no popup, no file in Downloads. Also adds an Open in SideStore share action."
        ),
        "iconURL": ICON_URL,
        "tintColor": "3b6ef5",
        "category": "utilities",
        "screenshots": [],
        "appPermissions": {"entitlements": ["com.apple.developer.associated-domains"], "privacy": {}},
    })

    row = {
        "version": version,
        "buildVersion": build,
        "date": today,
        "localizedDescription": f"SideStoreBridge {version} (build {build}).",
        "downloadURL": url,
        "size": size,
        "minOSVersion": "17.0",
    }
    versions = [v for v in app.get("versions", []) if v.get("version") != version]
    app["versions"] = [row] + versions[:4]

    # Older AltStore clients read these top-level fields.
    app["version"] = version
    app["versionDate"] = today
    app["versionDescription"] = row["localizedDescription"]
    app["downloadURL"] = url
    app["size"] = size

    with open(path, "w") as f:
        json.dump(data, f, indent=2, ensure_ascii=False)
        f.write("\n")
    print(f"SideStoreBridge {version} ({build}) -> {url}, {size} bytes")


if __name__ == "__main__":
    main()
