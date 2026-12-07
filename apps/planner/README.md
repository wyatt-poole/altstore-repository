# Planner

A small native iOS shell (SwiftUI + WKWebView, iOS 17+) around my planner web app.
The web app runs on my own server; this app just shows it full screen and adds a few
native touches. Bundle id `com.wyattpoole.planner`, installed with SideStore from
this repo's source (`apps.json`).

## What it does

- Full-screen web view, edge to edge. The page handles the notch itself
  (`viewport-fit=cover`); the background matches the page (light `#e7e4df`,
  dark `#171513`) so nothing flashes white.
- Pull to refresh. Swipe-back is off. Cookies and local storage persist.
- If the server can't be reached it shows "Planner server is offline" with a
  Retry button. On a cold start with the server off it tries WebKit's HTTP cache,
  so the last copy shows if the server allowed caching it.
- Reloads when you come back to the app after more than 60 seconds away.
- Links to other hosts (and things like `mailto:` or the Claude app) open outside.
- Three-finger long press opens a small settings sheet: the server host (not the
  path) and "Reset setup".

## Setup (deep link)

The server URL has a secret in it, so it is never in this repo. The app starts on a
setup screen that says "Open your setup link". Open a link like this on the phone:

```
wyattplanner://setup?u=<percent-encoded https URL of the planner>
```

For example `https://host.example/abc123/` becomes
`wyattplanner://setup?u=https%3A%2F%2Fhost.example%2Fabc123%2F`.
The app saves the URL (UserDefaults) and loads it. Opening a new setup link later
replaces it.

Fallback: copy the server URL (or the whole setup link), then long-press the
"Planner" title on the setup screen to paste it.

## JS bridge

The page can tell it's inside the app with `window.nativeShell === true`
(set at document start). Messages:

```js
const native = window.webkit?.messageHandlers?.native;
native?.postMessage({ type: "haptic", style: "light" }); // light | medium | success | warning
native?.postMessage({ type: "open", url: "https://claude.ai/" }); // opens outside the app
native?.postMessage({ type: "badge", count: 3 }); // app icon badge, 0 clears it
```

The first `badge` message asks for notification (badge) permission.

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
