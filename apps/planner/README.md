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

Full block and field list: [SCREEN_CONTRACT.md](SCREEN_CONTRACT.md). What 2.2 changed
for the native look: [NATIVE_FEEL.md](NATIVE_FEEL.md).

## Extras (2.1)

- Widgets (small, medium, lock screen rectangular and inline) read
  `GET {base}api/widget`. The app saves it to the App Group on each refresh and
  reloads the widgets; the widget also fetches on its own every 15 minutes.
  SideStore adds the team ID to the group (`group.com.wyattpoole.planner.<TEAM>`),
  so the group id is worked out at runtime from the bundle id.
- Siri and Shortcuts: "Mark current task done" (op `tick_now`), "What's next in
  Planner" (reads api/widget), "Add a Planner task" (op `add` with `title`, `m`),
  "Open Planner".
- Live Activity for the current task (title, countdown, next), from api/widget
  on each refresh, or a `{"type":"live_activity"}` hook.
- Local notifications from `GET {base}api/notifications`
  (`[{"id","at_ms","title","body"}]`), replaced whenever the list changes.
- `config.flags` (scripts, widgets, live_activity, notifications) switch each off.

## Building

CI does it: `.github/workflows/planner.yml` runs on pushes that touch
`apps/planner/` (or by hand from the Actions tab). It runs XcodeGen, builds for
`iphoneos` with signing off, zips `Payload/` into an unsigned `Planner.ipa`,
uploads it to the release `planner-<version>` (replacing the file on rebuilds) and
updates the Planner entry in `apps.json`. SideStore signs it on the phone.
A manual run with `publish` off (or any run off `main`) only builds and keeps the
.ipa as a workflow artifact.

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
