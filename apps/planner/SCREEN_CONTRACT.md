# Planner screen contract (app 2.2)

Everything the app shows comes from the server as JSON. This is the full list of
what the 2.2 renderer understands. Every key is optional unless marked; unknown
keys, block types and hook types are ignored, so the server can send newer things
to an older app safely. Defaults are chosen so the 2.1 server JSON already looks native.

## Endpoints

- `GET {base}api/screen?name=<name>[&args=<url-encoded JSON>]` returns
  `{"config", "screen", "hooks", "scripts"}`. `name=home` is the main screen; any other name is a sheet.
- `POST {base}api/action` with `{"op", "args"}` returns `{"screen"?, "sheet"?, "close_sheet"?, "hooks"?}`.
  409 means "refetch home". `screen` replaces home, `sheet` replaces (or opens) the sheet.
- Hooks in a polled home only run when they differ from the previous poll.

Every request from 2.3 on carries `X-App-Version: <version> (<build>)`.

## config

| key | meaning |
|---|---|
| `version` | shown in the debug panel |
| `kill`, `kill_message` | show only a "Paused" screen with the message and Try Again |
| `refresh_s` | poll interval (min 5, default 15) |
| `colors` | named colors: `name -> "#rrggbb"` or `{"light","dark"}` |
| `labels.offline` | text under the title when the server isn't answering |
| `flags.scripts / widgets / live_activity / notifications` | switch features off (default on) |
| `flags.theme_surfaces` | `true` = use the server's `bg/card/ink/mute/line` colors. Default `false`: system grouped colors (like Settings), only accents (`brick`, `green`, ...) come from `colors` |
| `flags.row_defaults` | default `true`: task rows get built-in context menu items and a "Later" swipe (see Row) |
| `flags.row_menus` | default `true`: long-press context menus on rows |
| `flags.classic_ui` | 2.4: `true` shows the classic (2.3) look on every phone, whatever its own "Classic look" switch says. Default `false` |
| `tap_debounce_ms` | default 600: the same action tapped again within this is dropped |
| `tap_lockout_ms` | default 400: all taps are dropped this long after the home or sheet content changes |
| `lock_while_sending` | default `true`: taps are also dropped while an action is on its way to the server |

### colorRef

Anywhere a color is taken (`color`, `tint`, `time_color`...): a key of `config.colors`,
a built-in name (`bg card ink mute line brick red green accent tint orange blue gray yellow purple teal destructive system_red system_green`;
`accent`/`tint` = `config.colors.accent` when the server sends it (2.3), else `brick`; it tints the app, primary buttons, ticks and toggles),
a hex string `"#rrggbb"`, or `{"light","dark"}`.

## Action

Anything tappable carries an `action`:

```json
{"op": "tick", "args": {"id": "a1"}}          // POST api/action
{"sheet": "item", "args": {"id": "a1"}}       // open (or replace) the sheet
{"hook": {"type": "toast", "text": "Hi"}}     // run one hook locally
```

Extra keys on any action:

| key | meaning |
|---|---|
| `confirm` | `{"title", "message", "button", "destructive"}`: native confirmation dialog first; the action runs only on the button. Defaults: title "Are you sure?", button "OK" |
| `haptic` | `light medium heavy success warning error`, or `none`. Replaces the default tap haptic |

Controls (stepper, toggle, textfield, picker, timepicker) add their new value as `args.value`.

## Sheets and taps (2.2)

- Taps go through a guard: the same action twice within `tap_debounce_ms` is dropped, and
  every tap is dropped for `tap_lockout_ms` after the content changes, and while an action is
  in flight. Steppers, toggles and pickers ignore changes during the lockout too.
- An action answer's `sheet` only refreshes the sheet that is already open, and only when its
  `name` and `args.id` match. It never opens a sheet or swaps to another item; use the
  `open_sheet` hook to open one on purpose.
- When a poll shows the home screen changed (another device), the open sheet is refetched.
  Text fields keep what is being typed while focused.

## Screen

| key | home | sheet | meaning |
|---|---|---|---|
| `title` | yes | yes | home: large navigation title; sheet: inline title |
| `subtitle` | yes | yes | home: small line under the large title; sheet: a note at the top |
| `title_display` | yes | yes | home: `"large"` (default) or `"inline"` (2.1 look: `nav_title` in the bar plus a big title in the list). Sheet: `"inline"` (default) or `"large"` |
| `nav_title` | yes | | the small bar title when `title_display` is inline |
| `toolbar` | yes | yes | list of `button` / `menu` blocks, drawn icon-only. Each may have `"placement": "leading" \| "trailing" (default) \| "bottom"`. More than 3 trailing items: the first 2 stay, the rest fold into an `ellipsis.circle` menu |
| `fab` | yes | yes | bottom toolbar: the first item shows icon + title (a `primary` button's icon gets its `.circle.fill` form when it exists, like Reminders' New Reminder), the rest are icons on the right. Per item `show_title` overrides |
| `fab_style` | yes | | `"toolbar"` (default) or `"floating"` (the 2.0 round buttons) |
| `blocks` | yes | yes | the content (below) |
| `empty` | yes | yes | `{"title", "icon", "text"}` for a native empty state when `blocks` is empty |
| `detents` | | yes | e.g. `["medium", "large"]` (default), numbers <= 1 are fractions, > 1 are points |
| `drag_indicator` | | yes | default `true` |
| `dismissable` | | yes | `false` stops swipe-down to dismiss |
| `close` | | yes | `{"label": "Done", "placement": "trailing" \| "leading", "hidden": false}` |
| `gone`, `gone_message` | | yes | `gone: true` closes the open sheet with a toast (default "That task was deleted on another device"). 2.1 servers: an `item` sheet titled "Gone" counts too |

## Layout rules (how blocks become a native list)

Screens render as an inset-grouped List (Settings style).

1. A top-level `section` block becomes a List section.
2. Other top-level blocks are grouped into untitled sections. A `divider` ends the
   current section and starts a new one (it never draws an empty cell).
3. `card` blocks and segmented button rows sit in a section of their own.
   Any block can force this with `"own_section": true` (or opt out with `false`).
4. In each untitled group a leading plain caption (`text` with `style: "caption"`,
   no `id`, no `action`, color unset or `mute`) becomes the section header; a trailing
   one becomes the footer. A group of only captions becomes a footer note.
5. An `hstack` made only of buttons: 1 or 2 buttons become separate rows; 3 or more become
   one segmented row. Override with `"as": "rows" | "inline" | "menu"` (`menu` uses
   the hstack's `label`/`icon`, default "More" / `ellipsis.circle`).
6. Inside a `card` (and `vstack`), blocks draw as plain views: buttons are system
   bordered buttons, hstacks stay side by side, dividers draw a line.

## Blocks

Every block: `type` (required), `id` (used for diffing, `scroll_to`, drag), `own_section`.

### section
`title`, `trailing` (right side of the header, monospaced digits), `footer`, `children`,
`collapsible`, `collapsed` (initial state), `header_style`: `"small"` (default, the
system's uppercase header) or `"large"` (headline, like Reminders).

### row
The planner row: `[tick] time title/sub [lock] [badge] [chevron]`.

| key | meaning |
|---|---|
| `title` | wraps to 3 lines |
| `sub` | secondary line, wraps to 2 |
| `time` | leading column, monospaced digits; rows with a `time` key line up even when it's empty |
| `time_color` | colorRef (default secondary) |
| `layout` | `"stacked"` puts lock + time above the title (2.0 look) |
| `check` | `{"on", "action"}`: tick circle |
| `lock` | shows `lock.fill` (or `lock_icon`) as an accessory |
| `badge` | `{"text", "color"}`: tinted caption accessory |
| `chevron` | `true` shows a disclosure chevron |
| `strike` | done: struck through, secondary |
| `dim` | 60% opacity |
| `ghost` | greyed (45%), italic, never draggable, no built-in actions (a "won't fit" preview) |
| `highlight` | lightly tinted cell (the current task) |
| `indent` | green bar on the left (merged steps) |
| `action` | tap the row (the system cell highlight shows) |
| `hint` | VoiceOver hint for the tap (default "Opens details") |
| `draggable`, `drag_group` | drag to reorder inside the group; sends `{"op":"reorder","args":{"group","ids"}}` |
| `swipe` | `{"leading": [item], "trailing": [item], "exact": false}`; item = `{label, icon, tint or color, action}`. First item is the full-swipe one |
| `menu` | context menu items (below). `[]` = no menu |

Built-in defaults (`flags.row_defaults`, on by default) for **task rows** (a row with `id`
and `check.action`, not `ghost`) when the server doesn't send them:

- Trailing swipe gets **Later** (`to_end`) after the server's items, unless the row is
  done or locked, the list already has a `to_end`, or `swipe.exact` is true.
- Context menu (if no `menu`): Done (`tick`) or Mark as Not Done (`untick`), Start (`start`,
  hidden when the badge says "started"), Details (the row's `action`); then Later Today
  (`to_end`), Tomorrow / Next Day (`move` with `day: "next"`), Pin to Time (`lock`) or
  Unlock (`unlock`); then Delete (`delete`, destructive).
- Other rows get a menu of their swipe items, plus Details when their tap opens a sheet.

### Menu items
Used by `menu` blocks, row `menu`, and the toolbar overflow:

```json
{"label": "Tomorrow", "icon": "arrow.right", "sub": "Tue", "action": {...}, "role": "destructive", "disabled": false}
{"type": "divider"}
{"type": "section", "title": "", "items": [...]}
{"type": "menu", "label": "Move to", "icon": "calendar", "items": [...]}
```
`"destructive": true` or `"style": "destructive"` also make it red. Any `action` may carry `confirm` and `haptic`.

### button
`label`, `icon` (SF Symbol), `action`, `style`: `secondary` (default) `primary` `green` `destructive`,
`tint` (colorRef), `role: "destructive"`, `full` (stretch, inside cards), `chevron`, `value_text`
(right-aligned secondary text, like Settings), `display`: `"row"` (default in lists) `"bordered"`
`"prominent"`, `disabled` (toolbar), `show_title` (bottom bar).

In a list it's a plain row: icon in the label column, text. `primary` is tinted and semibold,
`green` green, `destructive` red, `secondary` normal text with a tinted icon. Inside cards
it's a system bordered button (`primary`/`green` filled).

### menu
A button that opens a native menu: `label`, `icon`, `style`, `tint`, `value_text`, `items` (menu items).
In a list it's a row with `chevron.up.chevron.down`; in a toolbar it's an icon.

### card
`children`, `tone`: `plain` (default) `outline` (lightly tinted cell) `ink` `brick` `green` (solid cell, light text),
`action` (tap anywhere), `inset: false` (draw it floating as in 2.0).

### banner
`text`, `sub`, `progress` (0...1), `tone`: `late` `early` (other = neutral), `tint` (colorRef, overrides tone),
`icon` (default: warning / checkmark / clock by tone), `compact` (default `true`: icon + text on a
lightly tinted cell; `false`: the old full color slab).

### text
`text`, `style`: `body` (default) `headline` `title` `caption` `mono`, `color`, `strike`.

### progress
`value` 0...1, `color`, `label` (VoiceOver). Native ProgressView.

### stepper
`label`, `value`, `step` (1), `min` (0), `max`, `action`. Sends 0.6 s after the last tap.

### toggle
`label`, `on`, `action`.

### textfield
`label` (small caption above), `value`, `placeholder`, `multiline`, `submit_label` (multiline: Save), `action`,
`commit_on_blur` (default true for single-line fields with a non-empty `value`: sends the edit when
the field loses focus or the sheet closes, if it changed). After the server answers 2xx a small
"Saved" check shows beside the label.

### timepicker
`label`, `value` `"HH:mm"`, `action` (sends `"HH:mm"`). Native compact DatePicker.

### picker
`label`, `value`, `options: [{"value","label"}]`, `action`. Native menu picker.

### badge, image, spacer, divider, hstack, vstack
`badge`: `text`, `color`. `image`: `sf` or `url`, `size`, `color`. `spacer`: `size`.
`hstack` / `vstack`: `children`, `spacing`; see layout rules for button hstacks.

## Hooks

`{"type": ...}`:

| type | keys |
|---|---|
| `haptic` | `style` |
| `toast` | `text`, `action_label`, `action`, `icon` (SF Symbol), `seconds` (default 3, or 5 with an action) |
| `open_url` | `url` |
| `clipboard` | `text` |
| `badge` | `count` (app icon) |
| `open_sheet` | `name`, `args` |
| `close_sheet` | |
| `scroll_to` | `id` (any block or row id) |
| `reload` | refetch home and the sheet |
| `script` | `name`, `args` (JavaScript from `scripts`) |
| `live_activity` | `action` start/update/end, `title`, `meta`, `end_ms`, `next` |
