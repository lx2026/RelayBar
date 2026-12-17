# House style

RelayBar and the reader draw from one palette, `HousePalette` in the `HouseStyle` module of `Packages/AppComposition` ([Task 069](../../task-specs/069-shared-paper-palette.md)). The Mac uses the system accent for selections, plugin marks, group actions and the Quick Add card. Mobile uses an adaptive blue for links, selections and primary actions.

How things move between states, with the same single definition for both apps, is in [Motion](motion.md).

## Library artwork

[LibraryIcon](../../../Packages/AppComposition/Sources/HouseStyle/LibraryIcon.swift) draws twelve marks for files, locations and the remote desktop. They share a 24-point grid and rounded joins. Below 28 points the outline is 1.7 units wide. Small marks omit interior washes, the second line of text and server slots. At larger sizes the outline is 1.4 units wide and a single 12% wash defines the main surface. A page, a bookmark and a pair of brackets distinguish documents without relying on color.

Paper uses slate for places, pine for network items and clay for media. Documents use the palette’s secondary text color. Each ink has a dark variant. Standard blends the three pigments 30% toward the system label. Selected Mac rows use white. Mobile viewer buttons and the Start navigation mark use the primary label color.

The first request caches a mask for the mark and its size class. Drawing resolves the current palette, including per-host appearance on mobile. The folder uses a higher resolution mask for the scalable Mac grid. Unknown plugin symbols keep the system rendering and bypass this cache. Compact mobile lists center a 28-point drawing in the 40-point thumbnail slot. File previews still fill that slot.

The artwork identifies content. Native action symbols, the menu bar status mark, warning colors and actual file previews keep their own roles.

## Tokens and forms

Each token has two forms. **Paper** is the reader's warm palette, light and dark. **Standard** uses the matching macOS semantic colour. UIKit uses the measured light and dark sRGB values of the macOS 27 standard appearance as inputs to the same mixing and contrast calculations.

| Token | Role | Paper (light / dark) | Standard |
| --- | --- | --- | --- |
| paper | main surface: the reader and its grid, the popover, the Plugins map | `#f8f8f6` / `#242526` | window background |
| panel | sidebars, side columns, the Settings window | `#f0f0ed` / `#292a2b` | under-page background where it is close to the window colour (contrast 1.25:1 or less), as on current macOS; otherwise the window background, as in light appearance on macOS 13 to 15, where the under-page colour is a mid grey |
| stage | the well behind a picture or preview | `#e4e5e1` / `#17191a` | under-page background |
| card | Settings boxes, rule cards, tiles, map nodes | `#ffffff` / `#343637` | control background in light; in dark the standard panel colour lifted 6% towards the label colour, so a box stays lighter than its panel |
| selected | an unfocused selection | `#d4d7cf` / `#3d403b` | unemphasized selected content background |
| ink | primary text | `#252823` / `#eeefeb` | label |
| muted | secondary text | `#585d54` / `#b5b9b0` | halfway between the secondary label and label colours, because the secondary label colour alone falls below 4.5:1 on a light window |
| faint | placeholder glyphs, the stopped-tunnel ring | `#8b8f86` / `#80847c` | tertiary label |
| line | hairlines | ink at 12% / white at 10% | separator |
| fill | fields, blocks, hover; pressed is the fill laid twice | ink at 7% / white at 8% | label colour at 7%, about as faint as RelayBar's earlier hover |
| amber | favourites | `#805000` / `#f1bd62` | system orange |
| red | destructive actions | `#b8241a` / `#ff6b62` | system red |
| button, buttonText | a prominent button and its text | `#30352d`, `#ffffff` / `#e2e6dc`, `#252823` | label, window background |
| running | a running tunnel or feature | `#28a745` / `#32d158` | system green |
| retrying | the retrying arc, a stuck feature | `#f08c00` / `#ff9f0a` | system orange |
| warning | orange status text | `#a34e00` / `#ffb340` | system orange, 45% towards black in light; then further, in 5% steps, until it keeps 4.6:1 on the standard paper, panel and card, plain and under the fill |
| failure | red status text, the failure triangle | `#c92a1e` / `#ff736b` | system red, 30% towards black in light and 25% towards white in dark; then further, in 5% steps, until it keeps 4.6:1 on the standard paper, panel and card, plain and under the fill |

macOS's own orange and red are too light for small text, so the standard form moves them as shown; that also keeps them readable on a highlighted row over the grey window of macOS 13 to 15. The paper dark failure red is a shade lighter than the popover's earlier `#ff6b62`, which fell just short of 4.5:1 on a dark card.

Text tokens hold at least 4.5:1 on every surface they are drawn on, in both forms and appearances: ink and muted on paper, panel, card, stage and selected, and on the fill over paper, panel and card, laid twice over paper (a pressed popover button) and at 1.6 times over paper (the reader's hovered details); warning and failure on paper, panel and card, and on the fill over paper (a highlighted popover row); amber, in the paper form, on paper, panel, stage and selected; button text on a button and paper on ink.

## Mobile controls

HouseStyle supplies `MobileMetrics`, `MobileAccent`, `MobilePrimaryButton`, `MobileSecondaryButton`, `MobileCancelButton` and `MobileFieldRow`. The address, SSH login and website port cards share a 1.5 pt blue focus outline. Cancel uses the native toolbar role, neutral ink and Escape. `mobilePortField` shows digits on the first keyboard and uses Next for a following field or Go for an immediate action. The [mobile navigation guide](../../designs/mobile-navigation.md) explains when each is used.

| Use | Treatment |
| --- | --- |
| Navigation | Native Liquid Glass groups. Use a neutral close symbol for dismissal, a chevron for Back and words for the action that discards or disconnects. |
| App-drawn actions | Minimum 44 pt square hit area, including padding. A standard 18 pt glyph may occupy less. Keep neighbouring hit areas separate. |
| Form | A solid 18 pt radius card, 16 pt horizontal inset and 54 pt minimum rows. Stack the label above the value as text grows. Keep the group on one side of a fold. |
| Main action | One large glass-prominent capsule, at least 50 pt tall. Blue `#2456A6` in light appearance and `#91B8FA` in dark appearance, with the paired button text. The same blue identifies links and selection. |
| Secondary actions | Plain system glass and an explicit accessible verb. Use a separate cancel action where an approval or deletion has consequences. Keep permanent approval less prominent than one-time approval. |

Forms use a readable column up to 410 pt wide, or 484 pt above the 620 pt layout threshold. Field values align at the leading edge. Empty hints on opaque cards use `HouseColor.muted` and entered values use ink. Numeric hints name an example. The label remains when typing hides the hint. A stacked row leaves 3 pt between label and field and 6 pt above the next divider. A short pane or editing on a phone reduces the top gap and introductory text. SwiftUI owns the bar margins, button shapes and material response to accessibility settings. Check text against the actual rendered material in each appearance.

## Drawing and switching

On iOS, `uiColor` resolves against the drawing trait collection. Form changes invalidate SwiftUI colour reads, mark views in connected window scenes for display and post `HousePalette.didChangeNotification` on the main thread. Applying the current form again does nothing.

A token's `nsColor` is a dynamic colour that picks its value from the active form and the drawing appearance whenever it is drawn. `HouseColor` (or `token.color`) gives the SwiftUI colour for the active form, and reading it records the read with Observation, which SwiftUI tracks in every body it draws, including a value's computed colour in a `ForEach` and a style's default made in a body. Views declare nothing for it. `HouseDivider` is a hairline in the line colour with a `Divider`'s size and direction.

`HousePalette.apply(_:)` switches the form, then redraws every open window at once, with every view keeping its state: SwiftUI views that read a token are drawn again in place, through Observation; every AppKit view in every window is marked for display, so a view that draws with a token in `draw(_:)` picks up the new value; and `HousePalette.didChangeNotification` reaches anything that keeps its own copy: the reader's grid background, which AppKit holds as a layer colour, and its open page. The reader draws its missing-thumbnail symbol from its name each time, because a stored tinted symbol keeps the colour it was made with.

The reader's Markdown and text pages take the reader column's paper as their page colour when they are made (read on the main actor and handed to the parser), a page already on show takes the new paper through a small style sheet added when the form changes, without loading again, and every page that finishes loading is given the paper of the form in use then, so a page made before a switch and shown after it still matches. HTML pages keep their own colours on their white card. RelayBar's Markdown, JSON, text and HTML previews keep their own page colours.

## Paper Appearance

`PaperAppearance.plugin` (id `paper`, title "Paper Appearance", summary "Uses warm paper colours in this app. Turn it off for standard system colours.", symbol `paintpalette`, group "Appearance") is in each app's plugin catalog and on by default: on is the paper form, off the standard form. There is one choice per app; the reader inside RelayBar draws with whatever RelayBar applies and stores no choice of its own. The plugin is one shared `Plugin.paperAppearance` (`HouseStyle/Plugins/PaperAppearancePlugin.swift`). Its node at the app's root, `paper-appearance`, is `PaperPaletteFeature`: the paper form while the plugin is on and, as its fallback, the standard form while it is off, each applying its form to `HousePalette` as it loads and offering nothing, since what draws reads the palette and the form the plugin declares (`PaperAppearance.form`), so a switch redraws every window once the tree has changed and the node is on the map either way. On mobile its node in each host's realm, `PaperAppearanceFeature`, is the plugin's place there for the host's own choice; it offers nothing and leaves the app's palette alone. The host's scenes and documents read their form from one source, the host's `PlaceCatalog.form` (what the plugins placed for the host declare), so they are right from the first paint, before that node loads, and stay right if it fails. Before the first window each app calls `PaperAppearance.prepare` with the saved choices, read with `PreferenceStore.peek()` before anything has loaded, so the first window already has the right colours. The choice is the `paper` key of the `plugins` object in the app's preference document, stored only when it differs from the default.

## Where each app uses it

- RelayBar's popover and profile editor: paper behind, ink and muted text, line hairlines, fill for hover and pressed, the status tokens for the glyphs and the orange and red text, card for the rule cards, line for their edges. The Quick Add card and selections stay accent.
- RelayBar's Settings window: panel behind, card boxes with line edges and dividers, ink and muted text, failure for an error note.
- The Plugins window in both apps: panel for the plugin and inspector columns, paper for the map, card for map nodes, line for dividers and node edges, ink and muted text, and the status tokens for the phase marks.
- The reader: every surface, text and mark, through `ReaderColors` (AppKit) and `ReaderPalette` (the SwiftUI alias for `HouseColor`), which pass through to the palette.

Alerts, menus and system controls keep their system colours.
