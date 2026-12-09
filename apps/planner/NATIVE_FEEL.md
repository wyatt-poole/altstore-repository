# Planner 2.2: native look and feel

Goal: look and behave like Apple's own apps (Settings, Reminders, Calendar) while
staying fully server-driven. Every new look or behavior is a key the server can set
(see SCREEN_CONTRACT.md); with no new keys, the 2.1 server JSON already renders the
native way. No server change is needed.

## Before / after

| Before (2.1) | After (2.2) |
|---|---|
| Warm stone page and cards from the server colors | System grouped background and cells (light/dark), server colors only for accents. `flags.theme_surfaces` brings the old surfaces back |
| Small "planner." in the bar, big date as a list row | Large navigation title (the date) that collapses on scroll, subtitle under it. `title_display: "inline"` keeps the 2.1 bar |
| Toolbar Undo/Trash/Redo as grey bordered capsules | Icon-only toolbar buttons (`arrow.uturn.backward/forward`, `trash`), extra items fold into an `ellipsis.circle` menu |
| Floating capsule "Add" + "Ask Claude" | Bottom toolbar: "Add" with `plus.circle.fill` and title on the left (like New Reminder), Ask Claude as an icon on the right. `fab_style: "floating"` keeps the old bar |
| Green/red sync dot | Nothing when online; `wifi.slash` in the bar and under the title when offline |
| Buttons as grey filled slabs | Plain list rows: SF Symbol in the label column, text; primary tinted + semibold, green, destructive red |
| Two or three buttons crammed in an hstack | 1-2 buttons become separate rows; 3+ become one segmented row (icon over label, the selected one tinted); `as: "menu"` makes a native Menu |
| `divider` drew an empty white cell | A divider starts a new section |
| Captions as grey text rows | Leading caption = section header, trailing caption = section footer |
| Cards, banner, day switcher all in one long group | Cards and segmented rows each sit in their own section |
| Banner as a big red slab | Compact row: tone icon, text, secondary line, native progress, lightly tinted cell |
| Rows: tap gesture, time stacked above the title | Rows are Buttons (system cell highlight), time in a leading column of monospaced digits, lock as an SF Symbol accessory, title wraps to 3 lines |
| Badge as a white-on-color capsule | Tinted caption text (like Reminders' flags) |
| Swipe: Done / Delete | Done / Delete + Later (to_end) built in for open task rows |
| No long press | Context menu: Done, Start, Details, Later Today, Tomorrow, Pin to Time (or Unlock), Delete |
| Sheets: Close on the left, fixed detents | Inline title, Done (semibold) on the right, medium + large detents, drag indicator; all server-settable |
| Toast: ink capsule, 84 pt above the bottom | Material capsule like a system HUD, optional icon, action button with a 44 pt target, above the bottom bar, tap or swipe down to dismiss, announced to VoiceOver |
| Offline / paused: hand-built VStacks | ContentUnavailableView with Try Again; screens with no blocks show `empty` as one |
| No confirm dialogs | Any action can carry `confirm` -> native confirmation dialog |
| Fixed haptics | Any action can carry `haptic` (or `none`) |

## Tweak list by file

### Theme.swift
- `native` mode (default): `bg` = systemGroupedBackground, `card` = secondarySystemGroupedBackground, `ink` = .primary, `mute` = .secondary, `line` = .separator, `card2` = tertiary grouped. Server surface colors ignored unless `flags.theme_surfaces`.
- New named colors: orange, blue, gray, yellow, purple, teal, accent/tint, destructive/system_red, system_green.

### ScreenStore.swift
- `perform` checks `action.confirm` and parks the action in `pendingConfirm` until the dialog answers.
- `tapHaptic(action, fallback:)`: server `haptic` wins over the built-in one.
- `flag(name)` helper for `config.flags`.
- Toasts: `icon` and `seconds` from the hook; 3 s plain, 5 s with an action (was 4.5 s for all); VoiceOver announcement; default spring animation (was .snappy).
- Network error toast gets `exclamationmark.triangle`.

### ScreenList.swift
- Grouping: dividers split sections; leading/trailing plain captions lift to header/footer; caption-only groups become a footer note; cards and segmented rows get their own section (`own_section` overrides).
- Button hstacks: 1-2 -> rows, 3+ -> segmented row, `as` = rows / inline / menu.
- Sections: native small uppercase header by default (`header_style: "large"` for the headline look), `footer`, trailing text in monospaced digits, collapse chevron tinted, header has 44 pt tap area via the system header and is a VoiceOver button.
- `.listSectionSpacing(.compact)`, `.scrollDismissesKeyboard(.interactively)`.
- Removed the 72 pt spacer section (only kept for `fab_style: "floating"`).
- Rows: built-in swipe "Later" and context menus (`RowActions`), server `swipe.tint`, `menu`, `swipe.exact`; ghost rows never drag; default withAnimation for drag reorder.
- Removed the custom separator tint; system separators.
- Card cells: tone as the cell background; outline is a light tint instead of a drawn border.

### Blocks.swift
- New `inListRow` environment: buttons, dividers and hstacks draw differently in a list cell than inside a card.
- Button in a list: native `Label` (icon column aligned by the system), no custom padding or min height, chevron only on request, `value_text`.
- Button in a card: system `.bordered` / `.borderedProminent`, `.controlSize(.large)` when full width, no custom min height or shape; secondary tinted with the accent instead of grey.
- New `menu` block and shared `MenuItems` (items, dividers, sections, submenus, destructive role, disabled, subtitle).
- New `SegmentRow` (3+ buttons in a cell), no custom background or radius.
- Row: Button instead of tap gesture; time column with `@ScaledMetric` width (Dynamic Type); title 3 lines, subtitle `.subheadline` 2 lines; tick circle with a 44 pt hit area via `contentShape` inset instead of a 44 pt frame (rows keep the standard height); `ghost`, `chevron`, `hint`, `lock_icon`, `layout: "stacked"`.
- Removed row `.padding(.vertical, 4)` and `.frame(minHeight: 44)` that fought the List.
- Banner: compact by default (icon, `.subheadline` semibold, footnote, ProgressView), `tint`, `icon`, `compact: false` for the slab.
- Progress: native `ProgressView` instead of the hand-drawn capsule bar.
- Badge: tinted caption text, no capsule.
- Text `title` style: `.title3.weight(.semibold)` (was `.title2.bold`).
- Divider: nothing in a list, a line inside cards.
- Default animations instead of `.snappy`.

### HomeView.swift
- Large navigation title; `title_display: "inline"` keeps the 2.1 principal title.
- `ScreenToolbar`: icon-only top items with `placement`, overflow menu, bottom toolbar from `fab` (first item with title, `.circle.fill` symbol for primary), `show_title`.
- Removed `.toolbarBackground(theme.bg)` so the bar uses the system material on scroll.
- Removed the version label (it's in the debug panel) and the sync dot.
- Sheets: inline title, `close` (Done trailing by default), `detents`, `drag_indicator`, `dismissable`, `title_display`, bottom toolbar, subtitle as a footer note.
- `ConfirmDialog` modifier on home and sheet (whichever is on top).
- `EmptyScreen` and offline/paused states use `ContentUnavailableView`.
- Toast: `.regularMaterial` capsule, icon, 44 pt action, dismiss gestures, sits above the bottom bar (no magic 84 pt offset).

### planner.yml
- `publish` input (default true). Release and apps.json steps run only on main and only for pushes or `publish=true`; other runs upload the .ipa as a workflow artifact.

## Blind tester fixes (2.2.0)

- **Mashing:** `store.tap` drops the same action repeated within 600 ms and every tap for 400 ms
  after the home or sheet content changes or while an action is in flight (config
  `tap_debounce_ms`, `tap_lockout_ms`, `lock_while_sending`). Steppers, toggles and pickers
  ignore changes during the lockout. Dropped taps play no haptic.
- **Sheet stays on its task:** an action answer only refreshes the open sheet when name and
  item id match; a different item is ignored (the open one is refetched), and an answer never
  opens a sheet by itself.
- **Two devices:** a poll that changes home refetches the open sheet; if the item is gone
  (`screen.gone`, or the 2.1 "Gone" item sheet) the sheet closes with "That task was deleted
  on another device".
- **Text fields:** edits are sent on Return and, for fields editing an existing value, on blur
  and when the sheet closes (only if changed); a green "Saved" check shows after the server
  answers. A failed send is retried on the next blur.

## Things to check on the phone

- Long-press a row shows the menu; long-press then drag still reorders (the system lifts the row out of the menu). If drag ever fights the menu, set `config.flags.row_menus = false`.
- Full trailing swipe is Delete (the server's first item); Later sits next to it.
- The day switcher (3 buttons) is a segmented row; the add sheet's day choice too when it has 3.

## 2.3 polish (from DESIGN_RESEARCH.md; P-numbers are its principles)

| Change | Why |
|---|---|
| `UIDesignRequiresCompatibility` removed: bars, sheets, menus and the bottom toolbar use the current Liquid Glass (iOS 26, refined in iOS 27) | P1 |
| New `accent` color (soft terracotta, separate dark value) tints the app, primary buttons, ticks, toggles, progress; `brick` is only for warnings | P3, P4, P19 |
| Banner cell no longer tinted; tone shows in its icon and thin bar; text `.subheadline` regular | P3, P5, P18 |
| `outline` cards draw as plain cells (no pink wash); the current task row gets a faint accent wash instead of brick | P3 |
| Tick circles: tertiary label when open, accent when done (was mute / green) | P3, P4 |
| Row time column regular weight (was semibold); merged bar in accent | P18 |
| Section collapse chevron secondary (was brick) | P3 |
| Toast action in accent | P4 |

Server side (planner_screens.py, sent with the same 2.2 contract, so 2.2 apps get it too):

| Change | Why |
|---|---|
| Day switcher segments are text only | P16 |
| Banner: one line; its second line only when off track; progress folded into the banner (no separate green bar) | P11, P13 |
| "TIME-SENSITIVE" red card -> one grey footnote under the banner | P3, P11 |
| Now card: small "Now" label, title (headline), one time line, two buttons (one prominent: Start, or Done when started); tap the card for details; "Then ..." line dropped | P6, P7, P11, P20 |
| Review card with 3 buttons per change -> a "Review" section, one row per change (tap: small sheet with Approve as the one prominent button, Skip, Tell Claude; swipe right approve, left skip); "Approve All" row when there are 2+ | P6, P9, P12 |
| Top bar: Undo, Redo (when possible), Re-plan; Trash moved to More (with a count) | P11, P14 |
| Bottom bar: Add prominent, Ask Claude plain | P6, P14 |
| Row subtitle = one fact (length or time left) plus a real warning; the hint stays on the task sheet | P9 |
| Task sheet: time + hint as the sheet note; Done is the one prominent row; Lock / Marker as rows; "Do Alongside" and "Move" as menus; Delete last, red | P6, P8, P12, P17 |
| Labels shortened, title case: Re-plan, Delete, Move to Trash, Keep, Make It a Marker, Make Current Times the Goal, Sort by Time, Empty Trash, New Task | P8 |
| Long captions trimmed (add sheet, free time, marker) | P10 |

### Version, plainly (2.3)
- Home ends with a quiet footer line "Planner 2.3.0 (build N)", like Settings > About (the debug panel still has the details).
- Every request carries `X-App-Version: 2.3.0 (N)`; the server keeps it (`planner_screens.APP_VERSION`) and logs changes.

### Segmented rows (2.3)
- An hstack of 3+ buttons with no icons draws as the system segmented control (`Picker(.segmented)`) on a clear row, like Calendar's Day / Week / Month (P16). The primary button is the selected segment; picking another runs its action. With icons it keeps the 2.2 icon-over-label row.

### Sheets and diagnostics (2.3)
- With no `close.label`, a sheet's close button is the standard checkmark symbol (iOS 26+), so a task's "Mark as Done" row never sits next to a second "Done" (Toolbars HIG: prefer standard symbols; P15). A server `close.label` still shows text.
- Diagnostics: tap the version line at the bottom of home. The 2 s title long-press only existed with a subtitle or the inline title, and the three-finger press rarely fired over the List.

### Buttons and alignment (2.3.1)
- Card buttons draw icon + title by hand (HStack), with explicit colours: iOS 26 gave a Label's icon the tint inside a filled button (an invisible play icon on Start) and spread icon and title apart. No icon = no reserved slot, the title is centred.
- Filled buttons pick white or black text by contrast on the fill (the dark mode accent is light, so it gets black, like Apple's own light fills). All card buttons are semibold capsules of one height.
- Rows line up on the title's first line (time, tick, lock, badge), like Reminders, instead of centring on a two-line title.
- Sheet titles wrap to two lines (smaller when long) instead of "Lecture 12: second-order specs (HW...". The sheet note sits right under the bar, no tall blank gap.
- iOS 26 bottom bar: plain "plus" (a filled circle inside the glass circle looked doubled). Home's top edge is the hard style so rows don't show half through the title. `scroll_to` puts the target near the top, its section header still showing.
- The compact banner drops a leading text glyph since it already shows an SF Symbol.
- Bottom bar: the first item shows its title beside the icon ("+ Add"), drawn as an HStack because iOS 26 bar buttons draw a Label icon-only.
- Built-in row menu labels match the server's task sheet ("Later Today" / "Tomorrow" on today's rows, "To the End" / "Next Day" on later days), with today taken from the server's home (its day can run past midnight), not the phone's date.
