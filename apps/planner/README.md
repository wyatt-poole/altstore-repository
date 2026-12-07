# Planner

A native SwiftUI client (iOS 17+) for my planner. Bundle id `com.wyattpoole.planner`,
installed with SideStore from this repo's source (`apps.json`).

All planner logic lives on my server, so it can change without a rebuild. The app
fetches a ready-made view as JSON and draws it with native SwiftUI: lists, swipe
actions, drag to reorder, sheets and haptics. No web view.

## Setup (deep link)

The server URL has a secret in it, so it is never in this repo. The app starts on a
setup screen that says "Open your setup link". Open this on the phone:

```
wyattplanner://setup?u=<percent-encoded base URL, ending in />
```

For example `https://host.example/abc123/` becomes
`wyattplanner://setup?u=https%3A%2F%2Fhost.example%2Fabc123%2F`.
The URL is saved in UserDefaults; a new setup link replaces it.

Fallback: copy the base URL (or the whole setup link), then long-press the
"Planner" title on the setup screen to paste it.

Settings (server host and "Reset setup"): three-finger long press anywhere, or
More > Server settings.

## Server contract

- `GET {base}api/view` returns the whole screen: title, banner, progress, now card,
  days with items, trash.
- `POST {base}api/action` with `{"op": ..., ...}` (tick, untick, delete, restore,
  empty_trash, minutes, reset_minutes, rename, lock, unlock, set_time, merge, split,
  move, add, reorder, replan) returns the new view. A 409 means "refetch".
- `POST {base}api/ask` with `{"text": ...}` returns `{"ok": true}`. The app then copies
  the text, shows "Copied: paste it in the chat" and opens the chat.

The app refetches every 15 s while open, when it comes back to the foreground,
after each action (using the response) and on pull to refresh. If the server is
down the last view stays on screen (also cached on disk for cold starts), the sync
dot turns red and actions show an error instead of being queued.

## Building

CI does it: `.github/workflows/planner.yml` runs on pushes that touch
`apps/planner/` (or by hand from the Actions tab). It runs XcodeGen, builds for
`iphoneos` with signing off, zips `Payload/` into an unsigned `Planner.ipa`,
uploads it to the release `planner-<version>` (replacing the file on rebuilds) and
updates the Planner entry in `apps.json`. SideStore signs it on the phone.

To bump the version, change `MARKETING_VERSION` in `project.yml`; the build number
is the workflow run number.

Locally on a Mac:

```sh
brew install xcodegen ldid
cd apps/planner
xcodegen generate
xcodebuild -project Planner.xcodeproj -scheme Planner -configuration Release \
  -sdk iphoneos -destination 'generic/platform=iOS' -derivedDataPath build \
  CODE_SIGNING_ALLOWED=NO build
./scripts/package_ipa.sh
```

The icon is drawn by `scripts/make_icon.py` (Pillow) into
`App/Assets.xcassets/AppIcon.appiconset/AppIcon.png`.
