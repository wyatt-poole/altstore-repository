#!/usr/bin/env python3
"""Adds or updates the Study (watch) entry in apps.json.

Usage: update_source.py <apps.json> <version> <build> <download_url> <size_bytes>
A rebuild of the same version replaces that version's row. Newest 3 versions are kept.
"""
import datetime, json, sys

BUNDLE_ID = "io.github.studywatch.lookup"


def main():
    path, version, build, url, size = sys.argv[1:6]
    today = datetime.date.today().isoformat()
    with open(path) as f:
        data = json.load(f)
    app = next((a for a in data["apps"] if a.get("bundleIdentifier") == BUNDLE_ID), None)
    if app is None:
        app = {"name": "Study", "bundleIdentifier": BUNDLE_ID, "versions": []}
        data["apps"].append(app)
    app.update({
        "name": "Study",
        "developerName": "Wyatt",
        "subtitle": "Apple Watch question lookup",
        "localizedDescription": "Watch app for looking up study questions offline. Pick a topic, tap words from the "
                                "question until a short list remains, then tap it to see the answer. The iPhone app "
                                "is only a container that installs the watch app.",
        "iconURL": "https://raw.githubusercontent.com/wyatt-poole/altstore-repository/main/assets/IMG_2642.png",
        "tintColor": "34c759",
        "category": "utilities",
        "screenshots": [],
        "appPermissions": {"entitlements": [], "privacy": {}},
    })
    row = {"version": version, "buildVersion": build, "date": today,
           "localizedDescription": f"Study {version} (build {build}).",
           "downloadURL": url, "size": int(size), "minOSVersion": "16.0"}
    versions = [v for v in app.get("versions", []) if v.get("version") != version]
    app["versions"] = [row] + versions[:2]
    app.update({"version": version, "versionDate": today, "versionDescription": row["localizedDescription"],
                "downloadURL": url, "size": int(size)})
    with open(path, "w") as f:
        json.dump(data, f, indent=2, ensure_ascii=False)
        f.write("\n")


if __name__ == "__main__":
    main()
