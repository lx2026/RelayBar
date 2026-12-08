# Markdown rendering

The reader and the mobile app draw Markdown with the shared `MarkdownRendering` library. The reader shows the page in its document view ([Reader](reader.md)); the mobile app in its own ([Mobile app](mobile-app.md)).

## Rendering

Both readers render with the reader paper palette and load relative images from the document’s folder.

- Every line ending (CRLF and a lone CR) is read as LF before anything else, so the compatibility pass sees a CRLF document line by line, as CommonMark does.
- `MarkdownRenderOptions.sourcePositions` is off by default and changes nothing when off. The reader turns it on for the page it shows: every block cmark-gfm marks (paragraphs, headings, lists and list items, block quotes, table rows and cells) and the renderer's own code figures carry `data-sourcepos="line:column-line:column"`, and `MarkdownPage.positionedSource` holds the text those lines count, the compatibility pass's output. Mobile and the reference pages leave it off.
- Away from the main thread, the library runs the Obsidian compatibility pass, parses the result with swift-cmark 0.8.0's cmark-gfm in safe mode (CommonMark plus GFM autolinks, strikethrough, tasks and tables), and then rewrites the parsed tree: it writes code blocks, typeset math and table containers itself and removes anything else that would load. The result is one static HTML page with one stylesheet and no script.
- The macOS and iOS libraries share the HTML writer, syntax colours and font traits, and the Core Graphics bitmap and PNG encoder. Equations use transparent backgrounds and black ink at two pixels per point with the pixel dimensions rounded up. The page preserves the scaled descent for inline alignment and inverts the ink in dark appearance. On iOS, SwiftMath lays out an unattached label on the main actor, then the renderer draws its display list at the bounded output size.
- Text is selectable across the whole document, in a centred reading column capped at 680 points with 32-point side padding and additional bottom breathing room.
- One stylesheet serves light and dark appearance. Normal prose sits on the text background; callouts and blockquotes are quiet tinted containers; inline code and code blocks keep their own surfaces.
- Code blocks show their language, never wrap (they scroll sideways), and have a **Copy** control that puts the block's exact text on the pasteboard and shows a tick for about a second. Unlabelled code and unsupported languages are plain and monospaced.
- Tables keep the column alignment the document gives, wrap cell text to fit the reading column, and scroll sideways only when a cell cannot wrap.
- Headings, lists, tables and task checkboxes are ordinary HTML elements, so assistive technology reads them through WebKit. A plain bullet in a list that also has tasks is a bullet, not an empty checkbox.
- HighlighterSwift 3.1.0 highlights only explicit, supported languages, only when a code block is at most 64 KiB, and for at most 128 labelled code blocks per document; each block is highlighted once for each appearance. Overflow code remains plain and readable; Mermaid keeps its source-only safety label independently of that budget.
- SwiftMath 1.7.3 typesets at most 256 inline or display formulas per document and at most 4,096 characters per formula, as images embedded in the page. An inline formula sits on the text baseline. Display formulae keep their intrinsic reading size, are never enlarged, and shrink only when needed to fit the reading column or the 180-point display-height limit.
- A formula is typeset only if it parses, nests no deeper than 32 levels, and uses no colour command (`\color`, `\textcolor`, `\colorbox`): SwiftMath's typesetter stops the process on some lists its parser accepts, and both recurse as deeply as a formula nests. Refused, invalid and overflow formulas remain selectable source.
- Xcode app builds keep Highlighter's formatter plus the `github` and `github-dark` themes, and SwiftMath's default Latin Modern font, metrics, and license files. Unused highlight themes, alternate math fonts, and a package-development conversion script are removed from the generated app bundle.

## Obsidian reading compatibility

- Frontmatter becomes a compact properties callout with one visual line per property. Common indented list and block-scalar values are grouped with their top-level key rather than appearing as stray rows.
- Callout markers become labelled callout content with distinct title and body lines. Built-in types and aliases use a stable visual symbol; custom types fall back to the note treatment.
- Obsidian `+` and `-` fold markers are removed and their bodies remain expanded in the continuous read-only view, so remote text is never hidden. Nested callouts preserve their blockquote depth.
- Highlight markers are removed while their emphasis is preserved.
- A single non-space character in an Obsidian task marker is normalized to the completed GFM task state for rendering, including in normally indented nested lists. The downloaded source retains its original marker.
- Obsidian comments are hidden outside code.
- Up to 1,024 named definitions or Obsidian inline footnotes become superscript references and a numbered section at the document end. Named definitions support Obsidian's two-space or tab-indented continuation lines and blank-separated continuation paragraphs; overflow definitions and inline notes remain readable source.
- Up to 2,048 combined wiki links, tags, and footnote links remain visibly labelled but are not resolved.
- Valid inline tags preserve case, nested `/` paths, Unicode letters, and emoji. Numeric-only tags, leading, trailing, or doubled `/`, URL and CSS fragments, escapes, and tag-looking text inside code remain literal.
- Wiki aliases and embed size hints using Obsidian's table-safe `\|` delimiter are parsed without treating the escape as part of the remote target. Embed dimensions remain inert metadata and are not applied.
- Valid Obsidian block identifiers at the end of prose, list, or quote lines are hidden in reading mode. Escaped identifiers and identifier-looking text inside code remain literal; block references inside wiki-link targets remain inert labelled links.
- Up to 512 Obsidian embeds or Markdown images are handled per document: embeds become explicit not-loaded states, and so do images under `.placeholder`. Inline, full-reference, collapsed-reference, and shortcut-reference images keep their author-provided alt text visible and selectable; Obsidian `|width` and `|widthxheight` hints, including `\|` inside tables, remain inert and are omitted from the visible label. Undefined references remain literal, and overflow links, images, and embeds remain readable source.
- Inline and display math become private math-image references consumed only by the renderer.
- Inline code—including code spans that cross a soft line break—plus fenced and indented code is not rewritten, including when the code is nested inside a blockquote, callout, or list container.

## Active-content boundary

- Raw HTML never executes. HTML-looking spans are escaped before parsing so active tags such as `script` and `style` remain selectable literal text even when a tag spans lines or appears inside a Markdown link label; valid HTTP, HTTPS, mail, and email angle autolinks keep their link behavior. The parser then runs in safe mode, which leaves out any raw HTML and any `javascript:`, `vbscript:`, `file:` or `data:` destination that still reached it, and the renderer empties every remaining `data:` link.
- Obsidian embeds never fetch network or local content. Ordinary Markdown images follow `MarkdownRenderOptions.images`. Under the library's default, `.placeholder`, inline and reference-style images become compact not-loaded text with their alt label instead of an empty image tile, and an image the compatibility pass did not recognise is replaced the same way in the parsed tree, including inside table cells. Both readers pass `.passthrough`, which leaves each image to the parser, so the document view's own content policy decides what loads ([Security boundaries](../shared/security-boundaries.md)).
- Mermaid and other diagrams remain selectable source and never execute.
- Private wiki, tag, footnote, math and Copy URLs carry a random per-page capability token. Remote-authored private-looking URLs do not have that token, remain inert, and never bypass document enrichment limits; a forged math link is not typeset and a forged Copy link copies nothing.
- Markdown editing and remote writes are absent.

See [Security boundaries](../shared/security-boundaries.md), [Task 063 verification](../../verification/063-one-markdown-renderer.md) and [Task 002 verification](../../verification/002-read-only-markdown.md).
