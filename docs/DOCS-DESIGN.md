# Docs design system

How a page of the website docs is written and drawn. Read it before you write or change a chapter in
`docs/reference/`. The app has its own rules in [DESIGN.md](DESIGN.md).

The idea is one sentence: **a person can follow the page without reading all of it.** What you do comes first and
stays visible. What you might look up later is one click away, on the same page. Nothing is deleted to get there, because the
reference is also the spec.

## How it works

You write plain Markdown. `scripts/build-docs.py` draws it. What a piece of Markdown becomes follows from how it is
written, so there are no special tags to learn, and the same file still reads well on GitHub and in `llms.txt`.

A chapter is drawn this way when its id is in `DESIGNED` in `scripts/build-docs.py`. Its `####` topics fold when its
id is in `FOLDED`. Chapters move over one at a time: rewrite the chapter to these rules, add its id, build, look at
the page.

| Chapter | State |
|---|---|
| Getting started, Everyday use, the three guides | Written to this system |
| Features | Written to this system: 19 features in the fixed shape, their details as titled parts, the exact rules folded |
| Settings, Advanced, Privacy, For developers | Written to this system |
| How do I…, Glossary | Written to this system, as topic rows |
| Comparison pages | Their own layout (`compare_ui`), question cards shared |
| Threat model | Its own layout (`threat_ui`). Not yet |

## The shape of a page

1. **Title and one or two sentences.** What this page is for, in the reader's words.
2. **Sections (`###`).** Each opens with what a person needs: a sentence, then steps, cards, a short table or a note.
   This part is always visible, so keep it short.
3. **Topics (`####`), on a folded chapter.** One sentence that says the main thing, then everything else. The
   heading and that sentence are a card. A click anywhere on it opens the rest. The topics of a section are separate
   cards with a small gap between them, and an opened one keeps its frame with its edge lit.
4. **The way on.** A last line of links, or questions and answers.

A topic of one short paragraph is a row with nothing to open. Don't split it to get an arrow.

A topic's opening is one or two sentences, 300 characters at most. The build warns about a longer one, and a closed
row shows three lines of it at most.

A folded chapter has one **Open all** button at the top, for reading or searching the whole page. A link or a search
result that lands on a topic opens it. A long topic has a **Close** button at its foot.

## Components

Each one is ordinary Markdown. The left column is what you write.

| Write | It becomes | Use it for |
|---|---|---|
| A numbered list | **Steps**: numbers joined by a line down the page | Things done in order |
| A step that starts `**Title.**` | A step with a title line and the text under it | Steps worth naming |
| A step that ends `: ` then one `` `command` `` | A **command block** with a Copy button | Anything typed in Terminal |
| A bulleted list right after a `###` or `####` heading | **Cards**, two across | The parts of a thing, or choices |
| A `####` topic on a folded chapter | A **topic row** that opens | Reference detail under a section |
| A `#####` heading inside `::: details` | A titled **part**, named in a list of links at the top of its topic | One aspect of a feature, such as its rules or its limits |
| `::: rules` … `:::` inside `::: details` | **Exact rules**: one quiet row at the foot of the topic that opens on a click. Its parts are named on their own row in the topic's list | How Hostwatch decides: thresholds, edge cases, limits, the fine print |
| A card that starts `**[Title](link).**` | A card you can click anywhere, with an arrow | Ways into other sections |
| A bulleted list where every item is `**Label:** text` | **Rows**: the label on the left, the text on the right | Parts, options, definitions |
| The same, when a label is *Blocked* or *You're asked* | Rows with **badges** | Outcomes |
| Any other bulleted list | Plain bullets | Everything else |
| A table | A framed **table** | Two or more things compared on the same points |
| `> [!NOTE]` and `> [!WARNING]` | **Info** and **Warning** boxes | One thing the reader must not miss |
| A shortcut such as ⌥⌘T | A **key** | Every shortcut, wherever it is named |
| A paragraph that is only links: `More in [A](…) and [B](…).` | **Onward links**, as buttons | The end of a section |
| `### Questions and answers` with `####` questions | **Question cards**, and page data for search engines | The questions people type |
| A line that is only `![Caption](../images/site/name.webp)` | A **picture** of the window with its caption, full size on a click | One screen that replaces a paragraph of description |
| A line that is only `![Caption](../pipeline/name.svg)` | A **diagram** in the site's theme, the column's full width. A click opens a viewer to zoom, move and step through the page's diagrams | A diagram from `docs/pipeline` |
| A word the [glossary](reference/16-glossary.md) defines | Its **meaning on hover**, the first time in each section. On a phone the first tap shows it, the second goes to the glossary | Nothing to write: it happens by itself |

### Rules for each

- **Steps.** One action per step. Start with the verb. Five or six at most, then split the task.
- **Commands.** One command per step, alone after the colon, so it can be copied. Say what the reader should see
  after it.
- **Cards.** Two, four or six read best. Three short ones sit side by side, three long ones stack. A card is a title
  and at most two lines. More than that is a topic, not a card.
- **Rows.** Labels are two or three words. The text starts lowercase in Markdown and is capitalised on the page.
  Keep a label exactly as the app shows it when it names something on screen.
- **Tables.** The first column is the thing, short enough not to wrap. Three columns at most on a page a phone will
  read.
- **Notes.** One per section at most. A warning is for harm: data loss, a weaker Mac, something that can't be undone.
- **Onward links.** Up to four. Each goes to a section, not just a chapter, when one fits.
- **Pictures.** From the demo build only, so no real data is shown. Capture the window with its shadow on a
  transparent background (`screencapture -l`). It is shown without a frame. Encode the `.webp` with
  `cwebp -q 82 -metadata icc`: captures are Display P3, and without the profile the colours come out washed out. Keep a `.png` beside the `.webp`: it gives the
  size and is what opens on a click. The caption says what to look at, not what the picture is.
- **Glossary words.** A new term the docs lean on gets a `####` row in the glossary, one or two sentences. Names in
  bold or italics are never linked, because those are names of things on screen.

## Short topic, full details under it

A chapter people read to learn the product keeps each topic short: what it is and how to use it, in 40 to 140
words. The rest follows in the same topic between `::: details` and `:::`, which the page shows as soon as the topic
is opened, with no second button. One page, one menu entry, nothing lost. Features works this way.

The details have two depths. **In practice** comes first and is always shown: what you see, what you do, the common
cases. **The exact rules** follow between `::: rules` and `:::`, folded under one row: how Hostwatch decides, every
threshold, limit and edge case. A reader who wants to use the feature never wades through the spec, and the spec is
still there, one click away, in search and in `llms-full.txt`. A link to a part inside the rules opens it.

Ask of each part: does someone need this to use the feature today? Yes, it is practice. It explains why Hostwatch
did something, or what it does at the edges, it is a rule.

### The shape of a feature

Every feature on the Features page has the same shape, so the eye finds the same thing in the same place:

1. **One sentence:** what it does for you.
2. **A picture**, when the feature has a window worth seeing.
3. **Three rows:** *Where* it is in the app, what *You do*, and its *Default* (or the *Kinds* it comes in).
4. **The details,** in titled parts (`#####`). Their names come first as links, so a long topic reads as a short
   list before the text. How to use it comes first. The exact rules close the topic, folded (`::: rules`).

A feature is something you open or turn on. How it works inside, its rules, limits and edge cases, is a part of its
details, not a feature of its own. A part keeps the heading it had, so links to it still land and open it.

## Writing

- **Plain words, short sentences.** No jargon and no semicolons. The product is "Hostwatch".
- **The first sentence carries the topic.** On a folded chapter it is all most readers will see, so it must make
  sense alone. Write it last.
- **Say what the reader does, then what Hostwatch does.** "Click *Open Settings…*", then what happens.
- **Menu paths and button names in italics**, as the app spells them: *Settings ▸ Detection ▸ Learning day*.
- **Short sentences, short paragraphs.** A sentence over 35 words or a paragraph (or list item) over 90 fails the
  docs check. `python3 scripts/build-docs.py --lint` lists them. Split a long list item into rows, each with its own
  label, rather than one row holding an essay.
- **Show how a thing is written before using it.** A notation (a pattern, a rule line) gets a key at its first use.
- **Numbers and limits stay.** Shortening a page means moving detail into a topic row or to the chapter where it
  belongs. It never means dropping a fact.
- **A short page links to the long one.** When detail moves to another chapter, the short page ends with a link to
  it.

## Headings and links

- **A heading's text is its link.** `### The first day` is `#the-first-day`. Changing a heading breaks links to it,
  so search the repository for the old link first, including `scripts/build-docs.py`.
- **Headings are unique across all chapters.** A second "Timeline" anywhere would get `-2` and move other pages'
  links. Name the thing: "Heavy processes in Time Travel", not "In Time Travel".
- **In the menu a guide is named by its task.** "Detect an infostealer", not "How to detect an infostealer on a
  Mac": the page keeps the long title people search for, and `MENU_LABELS` in `scripts/build-docs.py` holds the
  short one. The page of short answers is "Quick answers" there, and it lists the longer guides too.
- **A `###` section gets a small icon** when its id is in `GROUP_ICONS` in `scripts/build-docs.py`. Add one for a
  new section.

## Look

Set in the generator's stylesheet. Listed here so new components match.

- **One accent: the text colour.** No brand colour in the docs. Orange is only for warnings.
- **No colour in the docs.** The site is white, greys and the product's own pictures, as the landing page is. The
  only colours are in notes: blue for Info, orange for a Warning. AI colour is kept to the landing page's AI-native tag.
- **Clickable and read-only look different without colour.** A clickable surface (link cards, the docs home's cards,
  topic rows) is one step lighter than the page, with a clearer edge and an arrow or chevron. Under the pointer its
  edge turns bright and a faint light follows the pointer. A read-only surface (rows of facts, tables, notes, plain
  cards, questions) is flat with a quiet edge and never reacts. The variables are `--surface`, `--surface-edge`,
  `--surface-edge-hot`, `--surface-base` and `--surface-line`. A new framed component uses them.
- **Set in.** Inside an opened topic, framed things drop back to the page tone, so they read as set into it.
- **An opened topic** keeps its frame with a bright edge, and its heading sits on a lighter band. 
- **Notes are the one place with colour,** because the colour means something: blue for Info, orange for a
  Warning. A tinted panel with an edge, icon and title in its colour, no side bar.
- **Corners** are 14 px, controls 10 px. Code blocks sit on the page tone.
- **Type:** Inter for everything you read, because its open shapes stay sharp at small sizes. Instrument Sans, the
  site's own face, for headings and the name. IBM Plex Mono for commands, keys, labels above things and numbers.
- **Text is at most 76 characters wide.**
- **The menu** has a line down its right side, a line down each opened list, and the current section marked on it.
- **Phones:** cards and rows become one column, tables keep every column on screen, commands wrap.
  Search and Contents share one row that slides away while you read down.
- **Light and dark.** Dark is the default. Colours come from variables: draw lines and tints with
  `rgb(var(--ink) / 0.08)` and never with a fixed white or black, so a new component works in both themes.
- **Paths in a table** break after a slash, never inside a name.

## Before you send a docs change

1. Run `python3 scripts/build-docs.py` and commit what it writes.
2. Open the page at desktop width and at phone width.
3. On a folded chapter, click **Open all** and read down the page once.
4. Check that links into the page from other chapters still work.
