# Planner

A native SwiftUI app (iOS 17+) that draws whatever my planner server tells it to.
Bundle id `com.wyattpoole.planner`, installed with SideStore from this repo's
source (`apps.json`).

The server sends whole screens as JSON blocks (text, cards, rows, buttons,
toggles, steppers, pickers...) plus hooks (haptics, toasts, sheets, open URL...)
and optional JavaScript snippets. The app renders them with native SwiftUI, so
the planner can change without a rebuild. Unknown block or hook types are skipped.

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

Debug panel: long-press the title for 2 seconds, or three-finger long press.
It shows the config version, server host (never the path), last error and last
action, with Reload, Clear cache, Reset setup and Run test hook.

## Server contract (short)

- `GET {base}api/screen?name=home` (or `name=<sheet>&args=<url-encoded JSON>`)
  returns `{"config", "screen": {"title", "subtitle", "toolbar", "blocks", "fab"}, "hooks", "scripts"}`.
- `POST {base}api/action` with `{"op", "args"}` returns
  `{"screen"?, "sheet"?, "close_sheet"?, "hooks"?}`. A 409 means "refetch".
- Hooks in a polled home screen only run when they differ from the previous poll,
  so a toast isn't replayed every refresh. Hooks in action responses always run.
- `config.kill = true` shows only `config.kill_message` with a Retry button.
- The last good screen is cached on disk and shown offline with a red sync dot.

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
