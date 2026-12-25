# Hostwatch design rules

Read this before adding or changing anything you can see. The basis is Apple's Human Interface Guidelines for macOS
26 and later (Liquid Glass): <https://developer.apple.com/design/human-interface-guidelines>. These rules are what the
guidelines mean in this app, and what we learned building it. `DesignRules` in the test suite fails the merge gate on
the ones a machine can check.

## 1. Controls

- **Native first.** Use the system control that already does the job: Toggle for on and off, Picker for one of a few
  choices, Menu for several related actions, a Button for an action.
- **An action is a button, never a link.** Blue link text means "go somewhere" (a web page, help). Secondary actions
  use `.buttonStyle(.glass)` at `.controlSize(.small)`, and a view has at most one prominent action
  (`.glassProminent`). `.buttonStyle(.link)` fails the gate.
- **Two or more related actions on a row are one menu** with a labelled button ("Add Program" opening "Always Allow a
  Program…" and "Always Block a Program…"), not a row of buttons or links.
- **Segmented switches that need icons use `IconSegments`.** SwiftUI's segmented picker on macOS draws a label's text
  and drops its icon.
- **No unlabelled icon-only controls for a feature people must find.** A toolbar's standard icons are fine. Every
  icon-only control has `.help` and an accessibility label.
- **Destructive actions confirm** (an alert naming what goes and what stays), unless they're harmless and say so
  (Forget: "decisions stay, and anything that happens again comes back").

## 2. Colour

- **Text uses the semantic colours:** primary, secondary, tertiary. Never encode meaning in grey shades alone.
- **Selection is raised in the text colour, not the accent colour:** `Color.primary.opacity(0.16)` behind full-strength
  text (`IconSegments`, the rail). The window's tab bar uses a Liquid Glass lens instead (`glassEffect`, moved with
  `glassEffectID`), as macOS's own toolbar controls do: still no accent colour. The user's accent can be graphite, which made accent-tinted selection
  look unselected.
- **Several selected rows are one block** (`GlassRowView`, `SelectionRun`): the selection fill joined across the run,
  rounded only at its ends, outlined round the whole run, one mark down its leading edge at the same place on every
  row. One row alone keeps the glass lens. A lens per row stacked into a grey wall. From two rows the toolbar shows
  `SelectionChip` ("12 Selected ×"), which clears them.
- **A group is a heading, never a tile** (`GroupRowView`): its band on the list's ground under a hairline, as Mail
  and Finder group. A filled tile is what selection looks like. Rows in a group are not indented: a lone row and a
  grouped one keep their columns in one line.
- **Page colours are calm:** a page's backdrop (`PageBackdrop`, `AreaAccent`) never wears red or pink, which read as
  alarm on a page you spend long on. The main page (Events) is grey (`PageBackdrop.grey`): its rows carry the colour.
- **Status colours are reserved:** red for stopped, blocked or critical, orange for attention and warnings, green for
  allowed or safe (and the AI check's draining bar, which leads to "allowed"), grey for pending or a question.
  Never the accent colour for something that must be noticed: it can be graphite. Always with an icon or a word, never colour alone.
  A fill in the attention colour (a count badge) uses `DS.attention`, a deeper orange: the system orange reads as yellow
  in Dark Mode, more so under Liquid Glass.
- **A danger sign is bright red with white on it:** a dangerous verdict or story card, *Known bad*, *Untrusted*, a red
  chip, the *Dangerous* pill. It fills with `DS.dangerFill` and writes in `DS.onDanger`, never red words on a pale red
  tint, which read as old paint. Red text on its own (an error line) stays plain red.
  Chips on a danger sign are `OnDangerChip`: an important one solid white with red words, a minor one a quiet white
  veil, so they read on the red and apart from each other. A page or window backdrop never wears the
  severity: the card carries it. A card in a list (a story in Stories) stays neutral too: its icon and its signs carry
  the red, through `dangerSign()`.
- **Code colours** (`DS.Code`) are purple, blue, indigo and grey. Never red or green: in a difference those say removed
  and added.
- **Area colours say which page you're on, never a status:** Files indigo, Network Firewall teal, Events blue, Patterns pink (`AreaAccent`). They
  colour the page header's tile, its wash and hairline, and the backdrop's top pool. The area's state is a pill in its
  status colour beside the name. The Overview keeps the state's colour: it is about protection as a whole.

## 3. Type

- **SF Pro for names and words.** Monospaced only for data: paths, patterns, IP addresses, command lines.
  Numbers that change use `.monospacedDigit()`.
- **Hierarchy:** `.headline` for a section title, the body size for a row's name, `.caption` in secondary for its
  explanation. A page explains itself in one or two caption lines under its title.
- **Text styles first, then `DS.Face`.** The five sizes set by hand have names: `data`, `dataLarge`, `mark`, `dot` and
  `empty` (§10). The agent views had thirteen of their own, and the eye reads that as noise. `DesignRules` checks them.

## 4. Layout

- **One decision per card.** Every card has the same anatomy: icon, title, a subtitle that says what it covers, the
  on and off switch at the trailing edge, then a second line with the choices ("Any other program [Ask me ▾]" and
  "Add Program"), then chips for what you added. Places and destinations share `PlaceChoices` and `ExceptionChips`.
  A new feature of the same kind reuses them.
- **Every page works from the minimum window (1,240 × 720 points) to full screen.** Nothing of fixed width may make a
  row wider than the minimum. Bars choose between a full and a compact version with `ViewThatFits` (captions dropped,
  icons alone), and scroll sideways as a last resort. Captions keep one line (`.lineLimit(1).fixedSize()`).
- **Resizing stays smooth.** Never a `ViewThatFits` inside another one: each measures all its forms on every step of
  a resize, so nesting multiplies them. The outer bar chooses, and passes the form down (`ShowFilterPicker(icons:)`).
  What follows the width publishes only what changes the drawing (a column count), never the width itself. Hidden
  tabs keep their last size. The demo's `resizetiming` scene measures a step, per tab (`HOSTWATCH_RESIZE_TAB`).
- **Grids of cards measure their width** and choose their columns (`ProtectionOverview.columns`). `ViewThatFits`
  measures text as one unwrapped line and gets this wrong.
- **Fill the window where the content is a dashboard** (charts take the spare height). Lists and forms keep their
  natural height.
- **A page's bottom bar is `StatusBar`**, never a styled `HStack`: one height on every page, right under the list with no gap.
- **A sidebar collapses to a rail of icons**, never disappears: where you are and what waits stay in view.
- **Every state has its room.** Anything with two or more looks (a badge shown or not, *1* or *99+*, a running dot,
  selected or not, a glow) keeps one frame across all of them. Reserve room for the largest state, so nothing jumps
  when a state changes and no parent clips it. A mark that hangs past an edge goes through `cornerMark`, which makes
  the overhang part of the frame. `.offset` never pushes a mark out of its frame: a scroll view or a card's clip cuts
  it (the Agents rail's count did). `DesignRules` fails the gate on an offset mark.
- **A row's label and its control share the row's middle.** A form goes through `Pane`, whose `SettingsRow` centres
  every `LabeledContent` row. Never line a label up with a control by text baseline: a button reaches lower than its
  text, and the label rides high. `DesignRules` fails the gate on a grouped form outside `Pane`.
  Radio buttons go through `radioChoices()` and text fields through `SettingsField`, which keep the system's layout:
  under `SettingsRow` a field takes the whole row and its name disappears.
- **Sibling pages share one header.** Launches, Files and Network show the same controls in the same order:
  `AreaControls` (the mode, then how it decides behind ?), then `AreaActivity`. No … menu: an action sits where its
  subject is. An
  Overview card ends with one footer, its own page by its sidebar name.

## 5. Liquid Glass

- **Glass is for controls, navigation and what floats over content**: buttons, the tab bar's lens, the rail, a bar
  the content scrolls under, a panel over the desktop, the HUD. Group glass on one page in a `GlassEffectContainer`
  (spacing 0 keeps cards apart). It isn't only style: glass drawn apart is blurred again on every frame of the Dock's
  minimize animation, and the map and Stories dropped frames until theirs was grouped.
- **Content cards wear `cardSurface`, not glass.** Sections, lists, headers and panels beside a list sit on the page's
  fixed backdrop, where real glass looks the same but samples and blurs it again on every frame. `cardSurface` is a
  see-through fill with a light rim, drawn once, tinted the way glass is. One even fill (a gradient on a big card
  shows steps, so does a `drawingGroup` backdrop): 18% white in dark, matched to glass, 66% white and a dark hairline
  in light, more solid than glass so cards, text and pills read.
- **Light Mode has its own values where contrast needs them**: `cardSurface`, `DS.insetFill`, the lists' ground
  (`RowBand.ground`), `TableInk` and `StatusPill`. An AppKit colour with alpha comes from
  `NSColor(name:dynamicProvider:)`: `withAlphaComponent` on a system colour kept the look it was made in.
- **Don't put glass on glass.** A form inside a card uses a plain quaternary fill (`InsetPanel`).
- **Tint a card or glass only to carry state** (the status panel's green, purple or orange, an orange warning panel). The one
  exception is scope: the **Global rules** sections (Protected Files and Folders, Network Firewall) wear a light,
  fixed blue at 6% (`globalRulesCard`, `RuleSections.global`), with a globe beside the heading so the colour is never
  alone. Blue because no status uses it, fixed because the accent can be graphite. Nothing else is blue.
- **A section may wear the colour of what it is about** (`sectionWash`, under a `SectionSeal`): a `GlassSection`, and the
  Protection overview's Launches, Files and Network cards in their Events kind colours. A light from the top left corner,
  faded before the middle, never behind numbers or a chart, and always beside its seal and title.

## 6. Words

- **Plain language, no jargon.** Say what happens: "Any other program: Ask me", not "Others: Ask". Name the thing
  the way the person thinks of it.
- **Title case for buttons and menu items** ("Add Folder or File…"), sentence case for everything else.
- **An ellipsis when more input follows** ("Allow a Program…" opens a panel), none when the action happens at once.
- **No semicolons** in anything a person reads. Use a period or a comma.
- **Empty and off states say what to do next** ("Turn on Watch to see, hour by hour, what would be stopped.").

## 7. Feedback

- **Show waiting.** A check that takes seconds shows it is working and how long it may take (the AI notice's comet
  round its edge, with the seconds left where a notification shows its time). Time is shown by one animation, not by
  redrawing every frame.
- **Notices read like macOS notifications.** An icon with a badge for the kind or the outcome, a title that says what
  happened, a grey line under it, the body, the time top right. Neutral glass: the badge carries the colour.
- **Three notices at most.** Floating notices show three cards, newest on top, and stack the rest behind the third
  with a line that counts them, as macOS groups notifications.
- **One question at a time.** One action never opens two panels. A second question waits for the first answer and
  says how they relate ("You just allowed curl to run.").
- **Answer first.** A page about one thing opens with a sentence that answers its question ("Working for 12 min. 2
  things need a look."). Facts wait behind ⓘ.
- **Motion explains, or it isn't there.** A row that opens grows into what it opens (`matchedGeometryEffect`, the way
  All Sessions does it). Nothing moves for show, and Reduce Motion gets the end state at once.
- **Endless motion costs nothing.** What moves until work ends runs in Core Animation (`MovingLight`, `AIWorkingGlow`), never a SwiftUI
  `keyframeAnimator`, `repeatForever` or `TimelineView(.animation)`: those redraw the whole window every frame, its hidden tabs too.
  It stops while its tab isn't on screen (`tabOnScreen`), repeating symbol effects included.
- **Drawing only reads memory.** A view never asks the Keychain, the disk or LocalAuthentication while it draws: the
  engine reads once, off the main thread, and publishes the answer (`ThreatIntel.hasKey`). The Threat Lists page asked
  the Keychain on every draw and froze Settings for seconds on each switch to it or away from it.
- **Words that follow the clock tick together, on screen only.** "Idle 12 min" or a timeline's moving edge redraws through
  `ShownClock(every:)`, never its own `TimelineView(.periodic(from: .now…))`: each tick updates the whole window, so rows
  that started apart cost an update each, hidden tabs too. A question's countdown in its own window keeps its exact second.
- **A pick holds across views of the same thing.** Switching views opens the next one on it.
- **A page answers the click at once.** Tabs, Events' own pages (the list, Running Now, Agents) and the sections of
  Patterns and Protection switch through `PageDeck`: the click draws the page's shape (`PagePlaceholder`), and the page takes its place a moment later. Never
  hold the old page on screen while the new one gets ready. Only the page shown and the one before stay built
  (`VisitedTabs.kept`), and none is built ahead: a page off screen keeps every layer it drew, and all of them held 1.9 GB
  on a busy Mac. A page kept off screen follows its stores only while shown (`followsWhileShown`), never by observing them directly.
- **A sliding panel slides empty.** The chat slides in as glass alone, and its conversation and the page's room follow
  once it has arrived (`panel.settled`). Nothing every page reads changes while it moves: what lifts the Ask field
  reports to the `AskBarLifts` board, never through a preference read at the window root.
- **Undo, not "are you sure".** A quick act on a row happens at once and offers *Undo* beside the list for ten seconds,
  with ⌘Z after that (`AgentUndo`). Ask first only for what can't be taken back, such as ending a program.
- **Numbers agree with what they summarise.** A card's figures are the totals of its chart, a badge counts what the
  page lists.

## 8. Charts

- Follow the HIG chart guidance: a summary value that describes the chart above it, one shared scale for charts shown
  side by side, a legend, a readable top on the axis, hover detail, and VoiceOver (per-bar labels and an
  `AXChartDescriptor` for Audio Graphs).

## 9. Accessibility

- Every control has an accessibility label, a selected state uses `.isSelected`, related text is combined into one
  element, and nothing depends on colour or hover alone. Buttons that show on hover also show on the selected row,
  in its right-click menu and as VoiceOver actions.
- **A list you act on works from the keyboard:** arrows move, ↩ opens, Space previews, one letter per act. The keys
  are in a menu or beside the list, so they can be found.

## 10. Tokens

The numbers the Events and Protection pages settled on, named in `DS` (`Views/DesignSystem.swift`). A new view uses
the name, not a fresh number. Older views still write some of these as literals: change them to the name when you touch
them.

| Token | Value | Where |
|---|---|---|
| `DS.Space.xs` / `s` / `m` / `l` / `xl` | 4 / 8 / 12 / 16 / 20 | Gaps and padding, on a 4-point grid |
| `DS.Space.hero` | 18 | Inside a header card and a `GlassSection` |
| `DS.Radius.chip` | 8 | Chips, small tiles |
| `DS.Radius.inset` | 12 | Rows and `InsetPanel` inside a card |
| `DS.Radius.card` | 16 | `ListCard`, `SidePanel`, `cardSurface()` |
| `DS.Radius.section` | 20 | `GlassSection`, `AreaActivity` |
| `DS.Radius.hero` | 22 | `AreaHero` |
| `DS.Radius.notice` | 26 | A notice floating over other apps (the AI check) |
| `DS.floatingRoom` | 14 | Clear room around glass in a borderless window (questions, AI notices), with no window shadow |
| `DS.toolbarButton` | 36 | A toolbar button that brings its own glass: as large as the system's beside it |
| `DS.statusBar` | 28 | The bar at the bottom of a page (`StatusBar`), the same on every page |
| `AskBarSpace` | 40, 36 | The ask bar's height and its distance from the window's bottom. A page's list wears `clearsAskBar()`, what docks at the bottom `liftsAskBar()` |
| `DS.Face.data` / `dataLarge` | 11 / 12 monospaced | A path, command or address in a row / the one a panel is about |
| `DS.Face.mark` / `dot` / `empty` | 9 / 7 / 22 | A chevron or warning beside text / a state dot / an empty page's symbol |
| `DS.insetFill` | 6% black in light, 4.5% white in dark | A quiet panel inside a card |
| `DS.selectionFill` | primary at 16% | A selected row or segment |

- **Corners are always `.continuous`**, and a surface inside another has a smaller radius than its parent.
- **Colours** are tokens too: `AreaAccent` for pages, `AreaState.tint` for state, `RuleSections.global` for global
  rules, `TableInk.secondary` for the quiet columns of dense tables. Nothing else picks a raw colour for meaning.
- **Type roles:** `.title2.weight(.semibold)` for a page's name, `.title3.weight(.semibold)` for a section,
  `.headline` for a card's title, the body for a row, `.caption` in secondary for its explanation, rounded
  `.title3` with `.monospacedDigit()` for a figure.

## 11. Components

Reuse these before writing a new one. If a new view needs something close, change the component, not a copy of it.

| Component | What it is for |
|---|---|
| `AreaHero` | An area page's header: tile, name with `StatePill`, one sentence, controls, then the `FactStrip` |
| `HeaderActions` | The controls at a header's trailing edge, all at one size (`AreaHero` wraps its controls in it) |
| `HeaderButton` | A header's action: a glass capsule with an icon, a spinner and "…ing" while it works |
| `AreaControls` | An area page's header controls: `AreaModePicker`, then how it decides behind ? |
| `AreaModePicker` | The Off / Watch / Ask / Strict switch of an area |
| `cornerMark` | A count, badge or dot on a corner, its overhang inside the frame in every state |
| `AreaActivity`, `ActivityTopRow` | An area's chart beside what it found most |
| `cardSurface()` | A content card: the look of glass, drawn once, optionally tinted (§5) |
| `GlassSection`, `SectionSeal`, `sectionWash` | A page section on a `cardSurface`: a seal in its colour, title, subtitle, content. The seal and wash alone head the Protection overview's area cards |
| `InsetPanel` | Rows or a note inside a card |
| `EmptySeal` | The symbol over an empty page or panel, in a plain round seal |
| `ListCard`, `SidePanel` | A list on a page and the detail beside it |
| `PlaceChoices`, `ExceptionChips` | A card's second line of choices and the chips for what you added |
| `IconSegments` | A segmented switch that needs icons. An item without a symbol shows its title alone, for a picker of spans |
| `StatusFactView`, `OverviewFigure`, `CardFooter`, `OffHint` | Facts, figures, a card's way onward, an off state that says what to do. A fact that needs you takes `attention` (orange name and edge) and its fix as `action` |
| `SettingsSidebarPages`, `SettingsHealthStrip` | Settings at a glance: each page's value beside it, an orange dot where it needs you (`SettingsGlance`), and General's facts on top |
| `KindTile`, `CountCapsule`, `GroupHeader`, `GroupBand` | The Events and Patterns lists |
| `SearchActiveBar` | What the list is filtered by, and Clear |
| `UnselectOnClick` | A click on the selected row of a SwiftUI `Table` unselects it, after the double-click interval (Running Now) |
| `QuestionSplit`, `QuestionAnswers`, `QuestionKindHeader`, `QuestionSubject`, `QuestionIcon`, `QuestionFact` | A question that waits for your answer: facts left, judgement right, tinted by `QuestionTint`. The kind leads: a filled tile with its name, its colour faintly over the top (no stripe down the edge), and the subject on a labelled line (*Connects to*, *Runs*, *Opens*) |
| `QuestionInboxPanel` | Several questions as a deck: edges behind, a footer to step and answer a program's together |
| `AIWorkingGlow` | A comet of light round a card or capsule while an AI looks at something (the AI check notices) |
| `FoldingPanel` | A panel on the right with its hide button in its own corner, folding to a slim rail |
| `SidebarRail`, `RailButton`, `RailTile` | A sidebar that collapses to icons, `RailTile` for an icon that isn't a symbol (an agent's mark) |
| `RailStep`, `ExpandableText` | Things that happened one after another, as nodes on a line (the agent trace, `pulsing` for what is happening now, `time` for a column that says when, `quiet` for a step in passing as a dot), and long text that opens on More |
| `BranchRow` | A child under its parent as in a tree, an elbow from the line on the left: tool calls under the reply that made them |
| `ColumnResizer` | A column's edge you drag to resize it: a hairline on hover, the column-resize pointer, double-click for the standard width, VoiceOver adjustable. The agent timeline's names |
| `liveGlow(_:)`, `movingLight(in:color:)`, `WorkingChip` | Something working now: a faint tint in the colour of running work, a still edge, and a band of light crossing it every 2.2 s, then resting (Reduce Motion: tint and edge only). `WorkingChip` is an agent at work: a breathing dot and *Working*, the light passing over the chip. Every session state chip (*Working*, *Idle*, *Paused*, *Waiting for you*) takes its size from `stateChip()`. No spinning edges or halos. Running calls, live steps, working sessions and lanes |
| `TokenTag` | A model's token use as a quiet figure: a step's read and written, or a total, the cache spelled out on hover |
| `AgentLookPanel` | A review above a page: one thing at a time on a card with its buttons always shown, *1 of 4* and arrows to step, *Show All* for the list, keys, *Undo*, then *All reviewed*. Nothing when clean |
| `KeyedTitle` | A button's title with its key beside it, quieter (*Fine F*), where the keys work while the view has focus |
| `DiffStat` | Lines added and removed as git shows them: *+12 −4* and five blocks in proportion (`bar: false` in a tight row) |
| `AgentChangesView` | Files beside their difference, or all of them in one scroll with pinned headers (`AllChangesView`): a tile for created, edited or deleted, green and red lines with the changed words darker (`WordDiff`) and code in colour (`CodeInk`), unchanged stretches as one row |
| `PageBackdrop`, `SoftBackdrop` | Pools of colour behind a page, for its cards and glass to pick up |
| `SecondaryWindow`, `titleBarBlur()` | A window beside the main one (see §12) |
| `BlipView`, `BlipMood`, `Blip`, `AssistantBlip` | The assistant's companion: idle, listening, thinking, crunching, watching, found something, done, puzzled. One Canvas (`Blip.draw`, pure motion in `Blip.motion`). Frames run only while busy, for a moment after a change of mood (a hop with squash and stretch, a start, a head shake), during an eased blink or glance, and in large ones (≥ 40 pt, a float, a doze after 45 s alone). Eyes follow the pointer. `pokeable` ones bounce when clicked. Still with Reduce Motion, keeping each face. Its mood comes from the records' tones, never the model's words. In the chat and at the left of the Ask bar (26 pt, a click opens the chat). The answer above the bar carries no face |
| `AssistantAbilitiesView` | Beside the full-window chat: all the assistant can do from `AssistantAbilities`, in groups, each with an example chip to press |
| `QuickAskView` | A double-click's quick answer: a small window by the pointer, the verdict card, *Open Full Answer…* |
| `AssistantDock` | The assistant in the window: its field floating over the page, fixed to the window, its panel beside the page when both fit, over it as glass when not. Filling the window it is a page: no glass, text in a 760-point column, and it gives way when you go to a page |
| `VoiceButton`, `VoiceLine` | The microphone beside a question field: pushed in while it listens, with a ring that follows the voice, and the line that says so or why it can't |
| `AIGlowButton` | The one look for asking an AI: a glass capsule with a violet light inside, a circle with `iconOnly`. Only `main` (Chat, the one way in) glows at rest: the others are plain glass with violet sparkles and light up under the pointer. Pressed, it sinks and darkens with a violet edge (on a light window a clear violet tint and a thin violet edge, never grey), and `on`, while what it opens is open, is quieter: a faint tint and a hairline, the glow low, no ring. With `iconOnly` and `lit` it is Send: a solid circle in the AI's colours with a white arrow, faint while there is nothing to send |
| `CapsuleActionStyle` | A toolbar action beside `AIGlowButton`: the same glass capsule, type and fixed height, in the text colour (Pattern Composer, Tried to Connect). `iconOnly` makes a true circle as tall (`ClassifyListButton`, the same while Classify with AI runs and after). Never a tinted fill: a status colour goes on the icon alone |
| `StatusBar` | The bar at the bottom of a page: counts and quiet status in 11-point secondary text, 12 points in from the edges, 28 high. Events, Patterns, Stories, Network and Rules share it, so changing page doesn't move it |
| `SelectionChip` | "12 Selected ×" in a list's toolbar from two selected rows: the count a command acts on, and Clear (Esc) |
| `AskBarFlight`, `FlightAnchor` | The ask bar closing into the toolbar's Chat button and back: a clear window flies a glass capsule between two anchored views. Reduce Motion swaps them at once |
| `spotlight(_:)`, `spotlit(_:)`, `SpotlightRow` | What the assistant points at: a violet wash and outline round a control, a card or a table row, with `scrollsToSpotlight` on the list. A new control worth finding gets a case in `AssistantElement` |
| `PatternComposerView` | Approving many things at once: the words or a kind, the list by program with ticks and what is left for you, what you are about to approve and how it is checked (on top while it runs), then what happened with *Undo*. A `StepStrip` on top says where you are, a `ComposerBar` at the bottom has the one prominent button |
| `StepStrip` | A few steps that run one after another, side by side: done, where you are, working, waiting, stopped, skipped. `StepStrip.Mark` draws one in a list. Shown before the start, so you know what will happen |
| `ProcessMapView` | What one process does: who started it, the process, and what it did, joined by lines, then CPU and memory with why in plain words. Wide, side to side. Narrow, stacked. In the assistant and Watch Closely |
| `ProcessCostView` | Where a process's CPU and memory go: a split bar each, with a legend in words. Chart series colours, never status colours |
| `AssistantResultView` | What a lookup found: figures, a chart, filter chips, five rows and *Show All*, each row opens its page or asks about itself |
| `AssistantQuitCard` | Something the assistant asks you to end: macOS's facts, what stays and why, one button that asks for Touch ID, and *Force Quit* only for what stayed |
| `ChartReadout` | Over every resource chart: the scale in a column at its right with what 100% is (never over the data), dashed lines across, the peak as a ring on the line with its words above the chart where the card doesn't say them, and under the pointer the moment, the program there, its value and its peak |
| `Pane`, `SettingsRow`, `SettingsField`, `Footnote`, `InfoButton` | A Settings page's grouped form, scrolling under its header, each row's label and control on its middle, a field with its name on the left, and the line under a section: short, with the rest behind ⓘ |
| `SettingsTile` | A page's icon on a coloured tile, as System Settings draws its own: the colour names the page, never a state |
| `SettingValue` | Reads, sets and restores a setting, for Restore Defaults and Undo |
| `DangerZone` | What erases, last on its page, in red, each action confirming what goes |
| `AIFlowStrip` | Where evidence goes when an AI looks at it: this Mac, the local model, the strong model. What leaves the Mac has an orange edge and a globe |
| `HUDPreview`, `AICheckNoticePreview`, `PreviewWallpaper` | A setting with a look shows it: the HUD as set with the latest rows, the AI check notices in their style, both over the same desktop. A preview of glass that floats over other apps draws it as macOS does there, inactive (`HUDSurface(asInactive:)`): darker, flatter, a fainter rim |
| `ViewMemo`, `tabOnScreen` | A list a view works out from its stores: once per store revision, kept while its tab is hidden or minimized |
| `SteadyActivity`, `WindowActivity` | The window's active state held for hidden tabs and while minimizing, so focus changes redraw nothing there |

**One style everywhere.** Every SwiftUI root in the app, each window, panel and hosted row, wears
`.hostwatchStyle()`: buttons are Liquid Glass capsules, as the toolbar's controls are, never bordered rectangles. A
new window or panel adds it, and `DesignRules` fails the gate on one that doesn't. A style every view should share
goes there, not into one view.

**Nothing heavy in `body`.** Every tab stays alive, so a view's `body` runs at each publish of a store it watches,
hidden and minimized too. A scan of every pattern or connection there goes through `ViewMemo` (or the store's
`PatternIndex`), and anything bigger runs in the background. Busy redraws held up the window's minimize.
The window's active state is held steady (`SteadyActivity`): hidden tabs always see an active window, and the visible
one keeps its look while the window goes into the Dock and back. A view that must follow focus reads it inside the
visible tab only. A store's display-only announcement (counts, last-seen times, charts) goes through
`UIPresence.whenSeen`: held while no Hostwatch window is on screen, every 5 s while another app is in front.

**Header actions.** Everything at the trailing edge of a header is one size: the mode switch, a `HeaderButton` such
as **Check Now**, the help button and a ••• menu. A header's action is a capsule, like the toolbar's controls, never
a bordered rectangle, and it shows its own progress. `HeaderActions` sets the size and the glass style, so a control inside
it never sets its own `.controlSize`. A small button next to a regular switch sits lower and looks borrowed.

## 12. Windows

- **The main window** has the unified Liquid Glass toolbar, bridged from SwiftUI.
- **A window beside it** (Ask AI, Watch Closely, a story, a domain, a launch chain) is made with
  `SecondaryWindow.make`. The page runs under a clear title bar, the title shows over a blur that fades out
  downwards (`titleBarBlur()`), and the window opens over a full-screen Hostwatch. Without the blur, a page scrolled
  up ran into the traffic lights and the title. Its size is its own: content scrolls inside it and never grows it, it opens no
  larger than the screen, and `minSize` is the least the page works at.
  Its title is its kind only (*Story*, *Watch Closely*, *Ask AI*, *Domain*, *Launch Chain*), never the thing's name:
  a story's or a prompt's long title filled the title bar, and the page under it names it anyway. `DesignRules` checks it.
- **Settings** is a `SecondaryWindow` without the title blur (`titleBlur: false`): a glass search field over a glass
  sidebar of pages, both below the traffic lights, never under them, and each page has a fixed header over its scrolling form.
  It opens on the page you left.
- **A small fixed window** (Full Disk Access, Welcome, an update) has no title bar content of its own: its hero runs to
  the top edge, it moves by its background, and its title stays for the Window menu.
- `DesignRules` fails the gate on a resizable window with a clear title bar made by hand.

## 13. Checking your work

- Walk every state of what you changed: empty, one, the widest (*99+*, the longest name), selected, with other marks
  beside it, inside the scroll view or card it lives in, in light and dark.
- Build in debug and release (the release optimiser catches what debug accepts), run the related tests, and let the
  merge gate run the rest. Don't take screenshots to check UI unless you're asked: describe what changed so the
  person can look.
