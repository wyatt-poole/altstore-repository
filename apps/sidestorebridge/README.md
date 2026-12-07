# SideStoreBridge

Tap an `.ipa` / AltSource `.json` / `altstore://` link in Safari and it opens straight in SideStore:
no "Open in SideStore?" popup, no file in Downloads. Long-press still gives the normal
"Download Linked File" menu.

## How it works
1. **Safari Web Extension** (`WebExtension/Resources/content.js`) catches a single tap on a matching link and
   sends Safari to `https://wyatt-poole.github.io/ssb/<install|source>/?url=<link>`.
2. That domain serves `/.well-known/apple-app-site-association` (repo `wyatt-poole/wyatt-poole.github.io`),
   so iOS opens **SideStoreBridge** instead of loading the page (universal link, no prompt).
3. The app builds `sidestore://install?url=...` or `sidestore://source?url=...` and opens SideStore.
   App-to-app opens don't prompt. A `.json` that isn't really an AltSource (no `apps` array) goes back to Safari.
4. **Share extension "Open in SideStore"** does the same from Brave, Discord, etc. (shared link or first link in text).
5. Also: `sidestorebridge://install?url=...` / `source` / `open` for Shortcuts.

## Build
CI (`.github/workflows/build.yml`, macos-latest) runs XcodeGen, builds unsigned, fake-signs with `ldid` so the
Associated Domains entitlement stays in the binary (SideStore reads it to enable the capability), and publishes
`SideStoreBridge.ipa` as an artifact and as the `latest` release.

Local: `brew install xcodegen ldid && xcodegen generate && open SideStoreBridge.xcodeproj`.

## Bundle IDs
- App `com.wyattpoole.sidestorebridge` (SideStore makes it `com.wyattpoole.sidestorebridge.N228KQ7JL6` by default)
- Share `...share`, Safari `...safari`
- The AASA lists both app IDs. If you change the ID in SideStore's install dialog, update the AASA too.
