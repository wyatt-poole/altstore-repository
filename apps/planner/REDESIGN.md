# Planner redesign (built in 2.4.0)

Status: built in 2.4.0 (App/Redesign), wired to the same server JSON as the classic look; no server
changes. His calls (12/9): warm orange accent, Ask stays a third tab, done items folded behind "N done".
The mockups (App/Mockups, Debug builds, `-mockup <screen>`) stay for reference.

Rollback, no reinstall: Ask > gear > "Classic look", the same switch in Diagnostics and in iOS
Settings > Planner, or `config.flags.classic_ui = true` from the server (every phone). Reinstall:
2.3.0 stays in the SideStore source's versions list (`scripts/update_source.py` KEEP).

What maps where in 2.4: card "now" = Now hero; cards with button rows (review, moved) = review cards
under it; other cards (time-sensitive) = soft cards; "daynav" = the day capsule; banner = status pills;
day sections = the timeline (same swipes, menus and drag); Week tab = the server's "week" screen;
Ask tab = the "ask" screen; sheets = the server's sheets on the new surfaces (task sheets get round
action buttons). Screenshots of sample data: `shots/fixtures/v240`.

## The problem (his words, 12/9)

"Ugly, basic little text editor with walls of text, weird shapes and ugly flat buttons ... looks like a
web view from 2008. Everything's confusing and truncated or wrapped weird, buttons don't go where I
expect, giant settings pages open everywhere ... you lose context." He likes the minimalism, and likes
Claude Duet's look: large serif titles, airy off-white page, soft rounded cards, small round icon
buttons, one "Add a task..." pill with a mic, a floating tab bar, small status pills.

2.3 followed Apple's grouped-list rules to the letter (Settings look). That is exactly what reads as
"text editor": every block became a list row, every button a text row, every edit a full sheet.

## Principles

1. **One primary thing per screen.** Today = the Now card. Week = the day strip. A sheet = one task.
   One prominent (filled) button per view; everything else is a quiet round icon.
2. **Context is never lost.** Sheets are small (height detents, about half the screen) and the day
   stays visible behind them. No full-screen settings pages. Edits happen in place (time, length,
   note) and autosave: no Save buttons.
3. **No walls of text.** Titles max 2 lines, ideally 1: the server sends a short smart title
   ("Second-order specs") and the context as pills ("ME4555 · L12", "HW6 P4"), never the full
   "Lecture 12: second-order specs (HW6 P4)" string. Rows carry one fact line. Details are a tap away.
4. **Buttons look like buttons and stay put.** Round icon buttons with a one-word caption under them,
   in the same order everywhere: Done (filled) first, then +5 min, then Move / Pause, then More or
   Delete last. No truncated "A..." labels: if it does not fit, it is an icon with a caption.
5. **Status as pills, not banners.** "15 min behind", "Bed 1:00 AM", "2 to review" sit under the
   title. Tapping one opens the matching small sheet. No red slabs.
6. **Color means something.** One accent (terracotta) = now / primary / tappable. Amber = behind or
   late. Green = free time. Red only for due-today and Delete. Everything else is ink and soft greys.
7. **Calm, airy, a little character.** Warm paper background, white cards with hairline borders, a
   serif for headings. Character comes from type and the accent, not from decoration.

## Type scale

| Use | Font |
|---|---|
| Screen title ("Wednesday", "This week") | New York (system serif), Large Title, semibold |
| Hero title (Now card) | New York, Title, semibold |
| Sheet title | New York, Title 2, semibold |
| Day card / sheet section titles | New York, Title 3, semibold |
| Eyebrow (date over the title) | SF, Subheadline, medium, secondary |
| Row title | SF, Body, medium |
| Fact line, notes meta | SF, Footnote, secondary |
| Pills, captions under icons | SF, Caption / Caption 2, medium |
| Times | SF monospaced digits (Subheadline in rows) |

All are text styles, so Dynamic Type still scales everything. Serif only for headings.

## Palette

| Token | Light | Dark | Use |
|---|---|---|---|
| bg | #F6F3EE | #121110 | page, sheets |
| card | #FFFFFF | #1C1A18 | cards, input pill |
| well | #F0ECE6 | #262321 | icon circles, pills, steppers |
| border | #E9E3DA | #2D2A27 | 1 pt card borders, timeline rail |
| ink / ink2 / ink3 | #1D1B18 / #6E6860 / #ABA49A | #F3EFE9 / #A69F96 / #6B655E | text levels |
| accent | #C2603A | #E48A60 | Now, primary button, selected tab |
| accentSoft | #F7E7DD | #37241A | accent pill and icon backgrounds |
| amber / amberSoft | #A8681A / #F8ECD7 | #E6AC52 / #382B16 | behind, late, needs input |
| green / greenSoft | #3C7A4C / #E4EFE5 | #80C792 / #1C2E21 | free time, on track |
| red | #B83A2A | #EE7A68 | due today, Delete |

Server colors (`config.colors`) can still override every token.

## Components

- **Now hero card**: "Now" pill + "until 2:30", serif title (2 lines max), context pills, thin
  time-left bar with "25 min left", then four icon circles: Done (filled), +5 min, Pause, More.
  Tap the card body = task sheet.
- **Timeline row**: time (monospaced, right aligned) | rail with a dot (ring = upcoming, grey = done,
  amber = running late, moon = bed) | title (max 2 lines) + one fact line ("1 h · ME4570 · runs
  late") | lock glyph if pinned. Free time is a soft green block on the rail. Done tasks fold into
  "4 done" in the section label. Swipe and long-press menus stay as in 2.3.
- **Icon circle button**: 52 pt circle on `well`, SF Symbol, caption under it. Prominent = accent
  fill. Small 34 pt version inside cards (approve / skip).
- **Status pill**: tinted capsule, optional tiny icon, caption text, never wraps.
- **Add or ask bar**: one white pill above the tab bar, "+  Add or ask..." with a mic circle. Tap =
  the Ask sheet; it understands both "laundry after dinner" (add) and "what's next?" (ask).
- **Floating tab bar**: Liquid Glass capsule with Today / Week / Ask (Ask = past conversations and
  answers from Claude). Selected tab = accent icon on a `well` lozenge.
- **Small sheet**: height detent (about half), drag indicator, 30 pt corners, `bg` background, round
  close button top right. Large detent only on drag.

## How each current screen maps

| Now (2.3) | Redesign |
|---|---|
| Now card with big flat pills Done / +5 / Stop / Edit and a long title | Now hero: short serif title, context pills, icon circles with captions |
| Banner card, red warning, "I'm late, fix tonight" | "15 min behind" amber pill under the title -> Suggestions sheet |
| Review cards with truncated "A..." / "D..." buttons | Suggestions sheet: one card per change (old time struck through -> new time, one-line why), round skip / approve, "Needs input" pill when Claude needs a decision, "Approve 2" + "Tell Claude" at the bottom |
| Notes: giant text boxes, Save buttons, red "Delete note" rows | One note card inside the task sheet, 3 lines, autosaves ("Saved" check); deleting = clearing the text |
| Plan rows: long titles wrapping to 4 lines plus sub-lines | Timeline rows: short title, max 2 lines, one fact line |
| Item sheet: list of text rows (Mark as Done, Lock, Move, Delete) | Task sheet (half height): time cell editable in place (start -> end, -/+ length), icon row Done / +5 / Move / Pin time / Delete, note card |
| Add sheet with fields + Ask Claude in a separate bottom toolbar | One "Add or ask" bar; expanded it shows quick chips, the text with send + mic, and a live preview of what will move before anything changes |
| Day switcher (Tue / Today / Thu segmented) | Week tab: day strip (load bar per day, red dot = something due), then only fixed or due items per day; tap a day = that day's timeline |
| Top bar Undo / Redo / Re-plan, More section with Trash | Undo as one small circle in the header; Re-plan lives in Ask ("re-plan"); Trash and settings move to a gear in Ask's header |

## What the server would need (later, not in this step)

New optional keys, all backwards compatible with the 2.2 contract: a `short_title` and `tags` on
rows and the Now card; `status_pills` on home; a `timeline` style for the plan section; `suggestions`
as a list (from, to, why, needs_input); sheets get `detent: "half"`. The 2.x renderer stays for any
server that does not send them.

## Open questions for Wyatt

1. Accent: terracotta (shown), or another single color?
2. Ask tab: keep as a third tab, or drop it and let the bar be the only way in (2 tabs)?
3. Done tasks: folded into "4 done" (shown), or shown greyed in the timeline above Now?
