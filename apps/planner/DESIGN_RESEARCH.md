# Planner design research (2.3 polish)

Why the 2.3 screens look the way they do. Sources first, then the principles, each with what it
changes in this app. NATIVE_FEEL.md "2.3 polish" cites these by number (P1 ... P20).

## Sources

Apple (read from the live Human Interface Guidelines, December 2026):
- Buttons: https://developer.apple.com/design/human-interface-guidelines/buttons
- Lists and tables: https://developer.apple.com/design/human-interface-guidelines/lists-and-tables
- Color (incl. "Liquid Glass color"): https://developer.apple.com/design/human-interface-guidelines/color
- Sheets (button placement updated March 24, 2026): https://developer.apple.com/design/human-interface-guidelines/sheets
- Toolbars: https://developer.apple.com/design/human-interface-guidelines/toolbars
- Layout (updated September 9, 2026): https://developer.apple.com/design/human-interface-guidelines/layout
- Materials (Liquid Glass): https://developer.apple.com/design/human-interface-guidelines/materials
- Menus (icons, updated June 8, 2026): https://developer.apple.com/design/human-interface-guidelines/menus
- Context menus: https://developer.apple.com/design/human-interface-guidelines/context-menus
- Typography: https://developer.apple.com/design/human-interface-guidelines/typography
- Dark Mode: https://developer.apple.com/design/human-interface-guidelines/dark-mode
- WWDC26 "What's new in SwiftUI" (session 269): https://developer.apple.com/videos/play/wwdc2026/269/
  (Liquid Glass "automatically takes on its updated appearance" in the 2027 releases and follows the new
  Liquid Glass slider; toolbar visibility priority and auto-minimizing; swipe actions on any view;
  reorderable containers; confirmation dialogs with item binding)

iOS 27 coverage (search results; macrumors.com was not reachable from this session):
- MacRumors, "Here's How Liquid Glass Is Changing in iOS 27" (June 10, 2026):
  https://www.macrumors.com/2026/06/10/how-liquid-glass-is-changing-in-ios-27/
- Tom's Guide, iOS 27 refined Liquid Glass: https://www.tomsguide.com/phones/iphones/ios-27-has-a-bunch-of-changes-including-a-refined-liquid-glass-design-but-how-much-has-changed-from-ios-26
- TweakTown, Liquid Glass slider after a year of readability complaints:
  https://www.tweaktown.com/news/112090/apple-is-adding-a-liquid-glass-slider-in-ios-27-after-a-year-of-user-complaints-about-readability/index.html
- SiliconANGLE, WWDC26 recap: https://siliconangle.com/2026/06/08/apple-refines-liquid-glass-design-expands-child-safety-tools-wwdc/

What people like in planner and to-do apps:
- Things 3 (two Apple Design Awards, 2009 Mac and 2017 iPhone): MacStories review
  https://www.macstories.net/reviews/things-3-beauty-and-delight-in-a-task-manager/ ; App Store story
  https://apps.apple.com/us/story/id1390028519 ; Cultured Code https://culturedcode.com/
- Structured (timeline planner): App Store reviews https://apps.apple.com/app/structured-daily-planner/id1499198946 ;
  AppleInsider review https://forums.appleinsider.com/discussion/230281
- Tiimo (ADHD visual planner): App Store https://apps.apple.com/app/1480220328 ;
  TWiT piece https://twit.tv/posts/tech/how-tiimo-makes-task-and-time-management-easier-neurodiverse-users
- TickTick vs Todoist vs Things: Zapier https://zapier.com/blog/ticktick-vs-todoist ;
  Capterra https://www.capterra.com/compare/119096-170641/Things-vs-TickTick

## What the research says, in one paragraph

iOS 27 keeps Liquid Glass and refines it (better diffusion and readability, a system intensity slider,
stronger tinted mode); apps built with the current SDK pick it up with no code. Apple's own guidance is
consistent across pages: system components and system grouped colors, color used sparingly and only
for meaning, one (at most two) prominent buttons per view, short labels, short rows, progressive
disclosure, standard toolbar symbols without borders, Done on the trailing edge of a sheet. Users say
the same thing in their own words: Things is loved for restraint ("simple is hard", "the most
consistent app"), TickTick is the one called "cluttered", Structured and Tiimo are praised for a calm
timeline that shows "one class at a time" and what's next, and criticised for confusing navigation.

## Principles and how each maps to this app

1. **Current system look (Liquid Glass), no compatibility mode.** iOS 27 fixed the readability
   complaints and apps adopt it automatically (WWDC26 269). -> Remove `UIDesignRequiresCompatibility`
   from Info.plist so bars, sheets, menus and the bottom toolbar use the current glass.
2. **Grouped background and cells from the system.** Color HIG, iOS: use systemGroupedBackground /
   secondarySystemGroupedBackground for grouped lists. -> Already the default (2.2); 2.3 also stops
   painting cells with color.
3. **Color only for meaning, sparingly; no colored slabs.** Color HIG: "Apply color sparingly", reserve
   it for status or primary actions; "Avoid using the same color to mean different things". -> The
   banner, the Now card and the review card lose their tinted cell backgrounds. Red/orange only means
   "late"; the accent means "tappable / primary".
4. **One calm accent.** Color HIG (app accent; Liquid Glass color): tint the background of the one
   primary action, keep labels monochrome. -> New `accent` config color (a soft terracotta instead of
   the saturated brick), used for the primary button, toggles, tick circles; `brick` stays for warnings.
5. **Never color alone.** Color HIG, Inclusive color. -> Pace keeps a small dot plus the tinted time;
   banner keeps an icon (checkmark / warning) next to the text.
6. **One prominent button per view.** Buttons HIG: "Keep the number of prominent buttons to one or two
   per view." -> Now card: one prominent (Start or Done) + one plain; item sheet: Done is the only
   prominent control; bottom bar: Add is prominent, Ask Claude is a plain icon.
7. **Use style, not size, to pick the preferred option.** Buttons HIG. -> The two Now card buttons are
   the same size: prominent vs bordered.
8. **Short, verb-first labels.** Buttons + Menus HIG ("Remove articles", start with a verb, title case
   in menus). -> "Re-plan (check sources)" -> "Re-plan"; "Delete (goes to Trash)" -> "Delete";
   "Set current times as the goal" -> "Make Current Times the Goal"; "Lock at 2:40" etc.
9. **Rows: succinct, one secondary fact.** Lists HIG: "Keep item text succinct"; list titles only and
   reveal the rest in a detail view. -> Row subtitle = one fact (length, or the one warning). The
   hint moves to the task sheet.
10. **Headers name a group; footers only explain.** Lists HIG. -> Short section headers ("Plan",
    "Review", "Move"); caption rows that repeated the obvious are gone; the one real explanation
    (what "goal" resets) is a footer.
11. **No repeated information.** Layout HIG (visual hierarchy) + Things' restraint. -> The
    "TIME-SENSITIVE" card repeated rows that already show a lock or "due"; it is now one quiet
    footnote line. "Then 2:40 ..." under the Now card repeated the next row; removed. Trash is in More
    only (it was in the top bar and in More).
12. **Progressive disclosure.** Layout HIG: "Use progressive disclosure ... menus, or nested views".
    -> Moving a task is one "Move" menu (Later Today, Tomorrow, other days) instead of 3-5 rows;
    done tasks and More stay folded.
13. **Most important first, reading order.** Layout HIG. -> Home order: day switcher, banner (one
    line), Now card, Review, Plan, More.
14. **Standard toolbar: few items, symbols, one group per side.** Toolbars HIG: "Choose items
    deliberately", "Prefer system-provided symbols without borders", aim for at most three groups. ->
    Top bar: Undo / Redo only. Bottom bar: Add (prominent) and Ask Claude.
15. **Sheets: title names the task, Done trailing, medium detent first.** Sheets HIG (2026 update). ->
    Already in 2.2; sheet notes shortened to one line.
16. **Segmented controls are text.** Segmented controls are compact, equal choices; icons over labels
    made the day switcher heavy. -> Day switcher sends text only ("Tue", "Today", "Thu").
17. **Destructive last and marked.** Context menus HIG ("list them at the end ... identify them as
    destructive"). -> Delete is the last row of the task sheet, red, no icon fill.
18. **Dynamic Type and standard text styles; few styles.** Typography HIG: text styles, avoid light
    weights, minimize styles. -> Now card title uses `.headline` (not a big `.title3`), time line
    `.subheadline` secondary; banner `.subheadline`; no fixed sizes.
19. **Dark Mode equally calm.** Dark Mode HIG: dimmer backgrounds, brighter foregrounds, not plain
    inversions. -> Accent and warning colors have separate dark values with similar perceived weight;
    no tinted cells to glow in the dark.
20. **What users like: calm, "what's now and next", fast entry.** Structured/Tiimo reviews ("one class
    at a time", "simplistic and clean view"), Things (focus on now, hide what can wait). -> The Now
    card is the hero: title, one time line, two buttons. Add stays one tap in the bottom bar.

## Timeline view (Structured style): not now

Reviews do praise Structured's timeline, but this app already shows times in a leading column, the
list is drag-to-reorder and swipe based (both native List features), and the screen contract would
need a new block type plus a new renderer. The research supports the list: Apple's Lists HIG
recommends rows for text that people scan, and the complaint users raise most about timeline apps is
navigation, not missing visuals. Left as a backlog idea: a `timeline` block (hour rail + blocks sized
by minutes) that a later server could send for a read-only "day at a glance".

## SDK note

The GitHub `macos-15-intel` runner tops out at Xcode 26 (no Xcode 27 image yet, December 2026), so CI
builds with the iOS 26 SDK. iOS 27 devices still render the refined Liquid Glass for iOS 26 SDK apps
(WWDC26 269: no code changes needed). No iOS 27-only API is used; anything newer than iOS 17 is behind
`if #available`.
