import MarkdownRendering
import XCTest

/// The Obsidian reading syntax the shared renderer translates, and the bounds on its work.
final class ObsidianCompatibilityTests: XCTestCase {
    func testCancellationStopsTheRealCompatibilityPassWithinBound() async throws {
        let source = Array(repeating: "==cancel me==", count: 40_000)
            .joined(separator: "\n")
        // The pass runs in a task already cancelled, so no machine is fast enough to finish it first. Finished, it
        // would turn every `==cancel me==` into a highlight; stopped, it hands back the source.
        let rendered = await Task.detached(priority: .userInitiated) {
            withUnsafeCurrentTask { $0?.cancel() }
            return ObsidianMarkdownCompatibility.renderSource(source)
        }.value

        XCTAssertEqual(rendered, source)
    }

    func testTranslatesObsidianReadingSyntaxWithoutFetchingOrExecutingContent() {
        let source = """
        ---
        status: ready
        tags: [relay, mac]
        ---

        > [!warning] Check the tunnel
        > Keep the service private.

        This is ==important== and links to [[Operations|the runbook]].[^note]
        ![[architecture.png]]
        Inline math is $x^2 + y^2$.

        $$
        \\int_0^1 x^2\\,dx
        $$

        %% hidden operational note %%

        [^note]: A local footnote.

        ```mermaid
        graph TD
          A[==literal==] --> B[[wiki literal]]
        ```
        """

        let rendered = ObsidianMarkdownCompatibility.renderSource(source)

        XCTAssertTrue(rendered.contains("> **Properties**"))
        XCTAssertTrue(rendered.contains("`status` — ready"))
        XCTAssertTrue(rendered.contains("> **⚠︎ Check the tunnel**"))
        XCTAssertTrue(rendered.contains("This is **important**"))
        XCTAssertTrue(rendered.contains("[the runbook](relaybar-wiki://open/"))
        XCTAssertTrue(rendered.contains("**Embedded file not loaded:** `architecture.png`"))
        XCTAssertTrue(rendered.contains("relaybar-math://inline/"))
        XCTAssertTrue(rendered.contains("relaybar-math://display/"))
        XCTAssertTrue(rendered.contains("#### Footnotes"))
        XCTAssertTrue(rendered.contains("1. A local footnote."))
        XCTAssertFalse(rendered.contains("hidden operational note"))
        XCTAssertTrue(rendered.contains("A[==literal==] --> B[[wiki literal]]"))
    }

    func testRendersFoldableAndNestedObsidianCalloutsAsExpandedReadingContent() {
        let source = """
        > [!faq]- Collapsed in Obsidian
        > The answer remains readable.
        >
        > > [!todo]+ Nested task
        > > This is ==ready== with [[Runbook|the runbook]].
        >
        > > > [!abstract]
        > > > A third level.

        > [!custom-question-type] Custom type
        """

        let rendered = ObsidianMarkdownCompatibility.renderSource(source)

        XCTAssertTrue(rendered.contains("> **? Collapsed in Obsidian**"))
        XCTAssertTrue(rendered.contains("> The answer remains readable."))
        XCTAssertTrue(rendered.contains("> > **☑︎ Nested task**"))
        XCTAssertTrue(rendered.contains("> > This is **ready**"))
        XCTAssertTrue(rendered.contains("[the runbook](relaybar-wiki://open/"))
        XCTAssertTrue(rendered.contains("> > > **▤ Abstract**"))
        XCTAssertTrue(rendered.contains("> > > A third level."))
        XCTAssertTrue(rendered.contains("> **ⓘ Custom type**"))
        XCTAssertFalse(rendered.contains("[!faq]-"))
        XCTAssertFalse(rendered.contains("[!todo]+"))
    }

    func testRendersObsidianCustomTaskMarkersWithoutRewritingIndentedCode() {
        let source = """
        - [?] Investigate
        > - [-] Deferred
        - [ ] Open
        - [x] Complete

        Code example:

            - [?] literal code sample
        """

        let rendered = ObsidianMarkdownCompatibility.renderSource(source)

        XCTAssertTrue(rendered.contains("- [x] Investigate"))
        XCTAssertTrue(rendered.contains("> - [x] Deferred"))
        XCTAssertTrue(rendered.contains("- [ ] Open"))
        XCTAssertTrue(rendered.contains("- [x] Complete"))
        XCTAssertTrue(rendered.contains("    - [?] literal code sample"))
    }

    func testTransformsCompatibilitySyntaxInsideFourSpaceNestedLists() {
        let source = """
        - Parent
            - [?] Nested ==important== [[Runbook|runbook]] %% hidden %%
            - ```markdown
              [[literal]] ==literal== %% literal %%
              ```
        """

        let rendered = ObsidianMarkdownCompatibility.renderSource(source)

        XCTAssertTrue(
            rendered.contains(
                "    - [x] Nested **important** [runbook](relaybar-wiki://open/"
            )
        )
        XCTAssertFalse(rendered.contains("hidden"))
        XCTAssertTrue(rendered.contains("[[literal]] ==literal== %% literal %%"))
        XCTAssertFalse(rendered.contains("**literal**"))
    }

    func testRendersInlineFootnotesAndKeepsCodeExamplesLiteral() {
        let source = """
        Inline note^[This is ==important== with [docs](https://example.com) and [[Runbook|runbook]].]
        Escaped \\^[not a footnote].
        `^[inline code]`

        > ```markdown
        > ^[fenced code]
        > ```
        """

        let rendered = ObsidianMarkdownCompatibility.renderSource(source)

        XCTAssertEqual(
            rendered.components(separatedBy: "relaybar-footnote://note/").count - 1,
            1
        )
        XCTAssertTrue(rendered.contains("#### Footnotes"))
        XCTAssertTrue(rendered.contains("1. This is **important**"))
        XCTAssertTrue(rendered.contains("[docs](https://example.com)"))
        XCTAssertTrue(rendered.contains("[runbook](relaybar-wiki://open/"))
        XCTAssertTrue(rendered.contains("\\^[not a footnote]"))
        XCTAssertTrue(rendered.contains("`^[inline code]`"))
        XCTAssertTrue(rendered.contains("> ^[fenced code]"))
    }

    func testRendersObsidianTwoSpaceMultilineFootnotes() {
        let source = """
        Read the details.[^detail]

        [^detail]: First line with ==highlighting==.
          Second line with [[Runbook|the runbook]].

          A second paragraph.

        This stays in the document.
        """

        let rendered = ObsidianMarkdownCompatibility.renderSource(source)

        XCTAssertTrue(rendered.contains("#### Footnotes"))
        XCTAssertTrue(
            rendered.contains(
                "1. First line with **highlighting**. Second line with "
                    + "[the runbook](relaybar-wiki://open/"
            )
        )
        XCTAssertTrue(rendered.contains("A second paragraph."))
        XCTAssertTrue(rendered.contains("This stays in the document."))
        XCTAssertFalse(rendered.contains("[^detail]:"))
    }

    func testHidesObsidianBlockIdentifiersOnlyOutsideCode() {
        let source = """
        Paragraph text ^paragraph-id
        ^standalone-id
        > ^quoted-block-id
        - List item ^list-id

        Escaped \\^literal-id
        `code ^code-id`

        `multiline code
        content ^multiline-code-id`

        [[Note#^paragraph-id|Linked block]]
        """

        let rendered = ObsidianMarkdownCompatibility.renderSource(source)

        XCTAssertTrue(rendered.contains("Paragraph text"))
        XCTAssertTrue(rendered.contains("- List item"))
        XCTAssertFalse(rendered.contains("^paragraph-id"))
        XCTAssertFalse(rendered.contains("^standalone-id"))
        XCTAssertFalse(rendered.contains("^quoted-block-id"))
        XCTAssertFalse(rendered.contains("^list-id"))
        XCTAssertTrue(rendered.contains("\\^literal-id"))
        XCTAssertTrue(rendered.contains("`code ^code-id`"))
        XCTAssertTrue(rendered.contains("content ^multiline-code-id`"))
        XCTAssertTrue(rendered.contains("[Linked block](relaybar-wiki://open/"))
    }

    func testParsesEscapedObsidianWikiPipesInsideTables() throws {
        let referenceToken = "table-preview"
        let source = """
        | Link | Embed |
        | --- | --- |
        | [[Basic formatting syntax\\|Markdown syntax]] | ![[Engelbart.jpg\\|200]] |
        """

        let rendered = ObsidianMarkdownCompatibility.renderSource(
            source,
            referenceToken: referenceToken
        )
        let wikiURL = try XCTUnwrap(
            rendered
                .split(whereSeparator: { $0 == "(" || $0 == ")" })
                .compactMap { URL(string: String($0)) }
                .first { $0.scheme == "relaybar-wiki" }
        )

        XCTAssertTrue(rendered.contains("[Markdown syntax](relaybar-wiki://open/"))
        XCTAssertEqual(
            ObsidianMarkdownCompatibility.internalValue(
                from: wikiURL,
                expectedScheme: "relaybar-wiki",
                referenceToken: referenceToken
            )?.value,
            "Basic formatting syntax"
        )
        XCTAssertTrue(
            rendered.contains("**Embedded file not loaded:** `Engelbart.jpg`")
        )
        XCTAssertFalse(rendered.contains(#"syntax\"#))
        XCTAssertFalse(rendered.contains(#"jpg\"#))
    }

    func testGroupsCommonMultilineFrontmatterValuesIntoProperties() {
        let source = """
        ---
        aliases:
          - Relay Bar
          - Port Forwarding
        tags:
          - remote
          - macOS
        description: |
          A focused remote reader.
          No vault indexing.
        ---

        # Document
        """

        let rendered = ObsidianMarkdownCompatibility.renderSource(source)

        XCTAssertTrue(rendered.contains("`aliases` — Relay Bar · Port Forwarding"))
        XCTAssertTrue(rendered.contains("`tags` — remote · macOS"))
        XCTAssertTrue(
            rendered.contains(
                "`description` — A focused remote reader\\. · No vault indexing\\."
            )
        )
        XCTAssertFalse(rendered.contains("> `- Relay Bar`"))
    }

    func testEscapesHTMLLookingSpansWithoutBreakingAllowedAutolinks() {
        let source = """
        <https://example.com/docs>
        <hello@example.com>
        <script data-value="unsafe">
        <javascript:alert(1)>
        """

        let rendered = ObsidianMarkdownCompatibility.renderSource(source)

        XCTAssertTrue(rendered.contains("<https://example.com/docs>"))
        XCTAssertTrue(rendered.contains("<hello@example.com>"))
        XCTAssertTrue(rendered.contains("&lt;script data-value=\"unsafe\">"))
        XCTAssertTrue(rendered.contains("&lt;javascript:alert(1)>"))
    }

    func testReplacesMarkdownImagesWithVisibleInertAltTextOutsideCode() {
        let source = """
        ![Architecture diagram](https://example.com/private.png)
        Inline ![deployment status](./status.svg "Current status") stays readable.
        ![](file:///Users/example/secret.png)

        `![inline code](https://example.com/literal.png)`

        ```markdown
        ![fenced code](https://example.com/literal.png)
        ```
        """

        let rendered = ObsidianMarkdownCompatibility.renderSource(source)

        XCTAssertTrue(rendered.contains("**Image not loaded:** Architecture diagram"))
        XCTAssertTrue(rendered.contains("**Image not loaded:** deployment status"))
        XCTAssertTrue(rendered.contains("**Image not loaded:** Unlabelled image"))
        XCTAssertFalse(rendered.contains("https://example.com/private.png"))
        XCTAssertFalse(rendered.contains("./status.svg"))
        XCTAssertFalse(rendered.contains("file:///Users/example/secret.png"))
        XCTAssertTrue(
            rendered.contains(
                "`![inline code](https://example.com/literal.png)`"
            )
        )
        XCTAssertTrue(
            rendered.contains(
                "![fenced code](https://example.com/literal.png)"
            )
        )
    }

    func testReplacesDefinedReferenceImagesWithoutChangingLinksOrCode() {
        let source = """
        ![Full diagram][asset]
        ![Collapsed diagram][]
        ![Shortcut diagram]
        ![Mixed case][MIXED   LABEL]
        ![Next line destination][next line]
        ![After heading][heading reference]
        [ordinary link][asset]
        ![Undefined image][missing]
        ![Code-only image]
        ![Fenced-only image]

        [asset]: https://example.com/full.png
        [Collapsed diagram]: https://example.com/collapsed.png
        [shortcut diagram]: https://example.com/shortcut.png
        [mixed label]: https://example.com/mixed.png
        [next line]:
          <https://example.com/next.png>

        # Reference boundary
        [heading reference]: https://example.com/heading.png

            [Code-only image]: https://example.com/code.png

        ```markdown
        [Fenced-only image]: https://example.com/fenced.png
        ```
        """

        let rendered = ObsidianMarkdownCompatibility.renderSource(source)

        for label in [
            "Full diagram",
            "Collapsed diagram",
            "Shortcut diagram",
            "Mixed case",
            "Next line destination",
            "After heading"
        ] {
            XCTAssertTrue(
                rendered.contains("**Image not loaded:** \(label)"),
                label
            )
        }
        XCTAssertEqual(
            rendered.components(separatedBy: "**Image not loaded:**").count - 1,
            6
        )
        XCTAssertTrue(rendered.contains("[ordinary link][asset]"))
        XCTAssertTrue(rendered.contains("![Undefined image][missing]"))
        XCTAssertTrue(rendered.contains("![Code-only image]"))
        XCTAssertTrue(rendered.contains("![Fenced-only image]"))
        XCTAssertTrue(
            rendered.contains(
                "    [Code-only image]: https://example.com/code.png"
            )
        )
        XCTAssertTrue(
            rendered.contains(
                "[Fenced-only image]: https://example.com/fenced.png"
            )
        )
    }

    func testDoesNotActivateMalformedOrParagraphInterruptingReferenceDefinitions() {
        let source = """
        Ordinary paragraph
        [paragraph lookalike]: https://example.com/not-a-definition.png
        ![Paragraph image][paragraph lookalike]

        ![Missing destination][empty]
        [empty]:

        ![Malformed destination][malformed]
        [malformed]: <https://example.com/unclosed.png
        """

        let rendered = ObsidianMarkdownCompatibility.renderSource(source)

        XCTAssertFalse(rendered.contains("**Image not loaded:**"))
        XCTAssertTrue(
            rendered.contains("![Paragraph image][paragraph lookalike]")
        )
        XCTAssertTrue(rendered.contains("![Missing destination][empty]"))
        XCTAssertTrue(rendered.contains("![Malformed destination][malformed]"))
    }

    func testHidesObsidianMarkdownImageSizeHintsWithoutDroppingAltText() {
        let source = """
        ![Chart|640x480](https://example.com/chart.png)
        ![Icon|96](https://example.com/icon.png)
        ![Reference chart|320][asset]
        ![Metric | p95](https://example.com/metric.png)
        ![|120](https://example.com/unlabelled.png)

        | Preview |
        | --- |
        | ![Table chart\\|240](https://example.com/table.png) |

        [asset]: https://example.com/reference.png
        """

        let rendered = ObsidianMarkdownCompatibility.renderSource(source)

        for label in ["Chart", "Icon", "Reference chart", "Table chart"] {
            XCTAssertTrue(rendered.contains("**Image not loaded:** \(label)"))
        }
        XCTAssertTrue(
            rendered.contains("**Image not loaded:** Metric \\| p95")
        )
        XCTAssertTrue(rendered.contains("**Image not loaded:** Unlabelled image"))
        for sizeHint in ["640x480", "|96", "|320", "240", "|120"] {
            XCTAssertFalse(rendered.contains(sizeHint), sizeHint)
        }
        XCTAssertTrue(rendered.contains("[asset]: https://example.com/reference.png"))
    }

    func testRendersObsidianTagsAsInertReferencesOutsideCodeAndURLs() {
        let referenceToken = "tag-compatibility"
        let source = """
        #meeting #inbox/to-read #status/✅ #status/❤️ and (#MixedCase).
        Numeric #1984, language C# and color color:#fff stay literal.
        https://example.com/#meeting
        https://example.com/?tag=#meeting
        \\#escaped
        `#inline-code`

        ```text
        #fenced-code
        ```
        """

        let rendered = ObsidianMarkdownCompatibility.renderSource(
            source,
            referenceToken: referenceToken
        )
        let tagURLs = rendered
            .split(whereSeparator: { $0 == "(" || $0 == ")" })
            .filter { $0.hasPrefix("relaybar-tag://") }
            .compactMap { URL(string: String($0)) }
        let tagValues = tagURLs.compactMap {
            ObsidianMarkdownCompatibility.internalValue(
                from: $0,
                expectedScheme: "relaybar-tag",
                referenceToken: referenceToken
            )?.value
        }

        XCTAssertEqual(
            tagValues,
            [
                "meeting",
                "inbox/to-read",
                "status/✅",
                "status/❤️",
                "MixedCase"
            ]
        )
        XCTAssertTrue(rendered.contains("#1984"))
        XCTAssertTrue(rendered.contains("C#"))
        XCTAssertTrue(rendered.contains("color:#fff"))
        XCTAssertTrue(rendered.contains("https://example.com/#meeting"))
        XCTAssertTrue(rendered.contains("https://example.com/?tag=#meeting"))
        XCTAssertTrue(rendered.contains("\\#escaped"))
        XCTAssertTrue(rendered.contains("`#inline-code`"))
        XCTAssertTrue(rendered.contains("#fenced-code"))
    }

    func testCompatibilitySyntaxDoesNotRewriteInlineOrFencedCode() {
        let source = """
        `==visible syntax== $x$ [[note]] %% comment marker %%`

            ==indented code== [[indented]]

        ~~~text
        ==fenced syntax== $y$ [[other]] %% literal %%
        ~~~
        """

        let rendered = ObsidianMarkdownCompatibility.renderSource(source)

        XCTAssertTrue(rendered.contains("`==visible syntax== $x$ [[note]] %% comment marker %%`"))
        XCTAssertTrue(rendered.contains("    ==indented code== [[indented]]"))
        XCTAssertTrue(rendered.contains("==fenced syntax== $y$ [[other]] %% literal %%"))
    }

    func testCompatibilitySyntaxDoesNotRewriteCodeInsideContainers() {
        let fencedCode = "> ==nested highlight== [[nested-wiki]] %% nested comment %%"
        let indentedCode =
            "> " + String(repeating: " ", count: 4)
            + "==indented highlight== [[indented-wiki]] %% indented comment %%"
        let listFencedCode = "  ==list highlight== [[list-wiki]] %% list comment %%"
        let listIndentedCode =
            "- " + String(repeating: " ", count: 4)
            + "==list indented== [[list-indented]] %% list indented comment %%"
        let source = [
            "> [!note] Code examples",
            ">",
            "> ```markdown",
            fencedCode,
            "> ```",
            ">",
            indentedCode,
            "",
            "- ```markdown",
            listFencedCode,
            "  ```",
            "",
            listIndentedCode
        ].joined(separator: "\n")

        let rendered = ObsidianMarkdownCompatibility.renderSource(source)

        XCTAssertTrue(rendered.contains(fencedCode))
        XCTAssertTrue(rendered.contains(indentedCode))
        XCTAssertTrue(rendered.contains(listFencedCode))
        XCTAssertTrue(rendered.contains(listIndentedCode))
        XCTAssertFalse(rendered.contains("relaybar-wiki://"))
        XCTAssertFalse(rendered.contains("**nested highlight**"))
        XCTAssertFalse(rendered.contains("**indented highlight**"))
        XCTAssertFalse(rendered.contains("**list highlight**"))
        XCTAssertFalse(rendered.contains("**list indented**"))
    }

    func testCompatibilitySyntaxDoesNotRewriteMultilineCodeSpans() {
        let source = """
        `[[wiki]]
        ==highlight== %% visible comment markers %% $x^2$`
        """

        XCTAssertEqual(ObsidianMarkdownCompatibility.renderSource(source), source)

        let unmatched = """
        `not a closed span
        ==still highlighted==
        """
        XCTAssertEqual(
            ObsidianMarkdownCompatibility.renderSource(unmatched),
            """
            `not a closed span
            **still highlighted**
            """
        )
    }

    func testInternalMarkdownURLsRoundTripUnicodeAndRejectWrongSchemes() {
        let referenceToken = "test-preview"
        let rendered = ObsidianMarkdownCompatibility.renderSource(
            "See [[運用ガイド|guide]] and $\\sqrt{x}$.",
            referenceToken: referenceToken
        )
        let urls = rendered
            .split(whereSeparator: { $0 == "(" || $0 == ")" })
            .compactMap { URL(string: String($0)) }

        let wikiURL = try? XCTUnwrap(urls.first { $0.scheme == "relaybar-wiki" })
        let mathURL = try? XCTUnwrap(urls.first { $0.scheme == "relaybar-math" })

        XCTAssertEqual(
            wikiURL.flatMap {
                ObsidianMarkdownCompatibility.internalValue(
                    from: $0,
                    expectedScheme: "relaybar-wiki",
                    referenceToken: referenceToken
                )?.value
            },
            "運用ガイド"
        )
        XCTAssertEqual(
            mathURL.flatMap {
                ObsidianMarkdownCompatibility.internalValue(
                    from: $0,
                    expectedScheme: "relaybar-math",
                    referenceToken: referenceToken
                )?.value
            },
            "\\sqrt{x}"
        )
        if let wikiURL {
            XCTAssertNil(
                ObsidianMarkdownCompatibility.internalValue(
                    from: wikiURL,
                    expectedScheme: "relaybar-math",
                    referenceToken: referenceToken
                )
            )
            XCTAssertNil(
                ObsidianMarkdownCompatibility.internalValue(
                    from: wikiURL,
                    expectedScheme: "relaybar-wiki",
                    referenceToken: "another-preview"
                )
            )
        }
    }

    func testLeavesCurrencyAndURLComparisonsUnchanged() {
        let source = "The fee is $5 and https://example.com/check?a==b."
        let rendered = ObsidianMarkdownCompatibility.renderSource(source)

        XCTAssertEqual(rendered, source)
    }

    func testLeavesPathologicalLongCompatibilityLineLiteral() {
        let source = String(
            repeating: "[[",
            count: ObsidianMarkdownCompatibility.maximumCompatibilityLineCharacterCount
        )

        XCTAssertEqual(ObsidianMarkdownCompatibility.renderSource(source), source)
    }

    func testBoundsLookaheadForUnmatchedWikiLinksWithinTheLineLimit() {
        let source = String(
            repeating: "[[",
            count: ObsidianMarkdownCompatibility.maximumCompatibilityLineCharacterCount / 2
        )

        XCTAssertEqual(ObsidianMarkdownCompatibility.renderSource(source), source)
    }

    func testBoundsTagURLLookbehindWithinTheLineLimit() {
        let source = String(
            repeating: ",#tag",
            count: ObsidianMarkdownCompatibility.maximumCompatibilityLineCharacterCount / 5
        )

        let rendered = ObsidianMarkdownCompatibility.renderSource(source)
        let renderedTagCount =
            rendered.components(separatedBy: "relaybar-tag://open/").count - 1

        XCTAssertLessThan(
            renderedTagCount,
            ObsidianMarkdownCompatibility.maximumInternalLinkCount
        )
        XCTAssertTrue(rendered.hasSuffix(",#tag"))
    }

    func testMathBecomesABoundedImageAndOversizedFormulaeStaySource() throws {
        let page = MarkdownRenderer.page(
            "$$\n\\frac{1}{2} + \\sqrt{2}\n$$",
            options: .init(referenceToken: "math-bounds")
        )
        let image = try XCTUnwrap(
            page.html.range(of: #"<img class="math"[^>]*>"#, options: .regularExpression)
                .map { String(page.html[$0]) }
        )
        func dimension(_ name: String) throws -> Double {
            let range = try XCTUnwrap(image.range(of: #"\#(name)="[0-9.]+""#, options: .regularExpression))
            return try XCTUnwrap(Double(image[range].dropFirst(name.count + 2).dropLast()))
        }
        XCTAssertTrue(image.contains("src=\"data:image/png;base64,"))
        XCTAssertGreaterThan(try dimension("width"), 0)
        XCTAssertLessThanOrEqual(try dimension("width"), 1_600)
        XCTAssertLessThanOrEqual(try dimension("height"), 500)

        let oversized = String(
            repeating: "x",
            count: ObsidianMarkdownCompatibility.maximumFormulaCharacterCount + 1
        )
        let rejected = MarkdownRenderer.page(
            "$$\n\(oversized)\n$$",
            options: .init(referenceToken: "math-bounds")
        )
        XCTAssertFalse(rejected.html.contains("<img"))
        XCTAssertTrue(rejected.plainText.contains(oversized))
    }

    func testCapsAggregateMathWorkAndPreservesRejectedFormulaSource() {
        let source = Array(
            repeating: "$x$",
            count: ObsidianMarkdownCompatibility.maximumRenderedMathCount + 4
        ).joined(separator: " ")

        let rendered = ObsidianMarkdownCompatibility.renderSource(source)

        XCTAssertEqual(
            rendered.components(separatedBy: "relaybar-math://inline/").count - 1,
            ObsidianMarkdownCompatibility.maximumRenderedMathCount
        )
        XCTAssertTrue(rendered.hasSuffix("$x$ $x$ $x$ $x$"))

        let oversizedFormula = String(
            repeating: "x^2 + ",
            count: ObsidianMarkdownCompatibility.maximumFormulaCharacterCount / 3
        )
        let oversizedBlock = """
        $$
        \(oversizedFormula)
        $$
        """
        XCTAssertEqual(
            ObsidianMarkdownCompatibility.renderSource(oversizedBlock),
            oversizedBlock
        )
    }

    func testCapsAggregateInternalLinksAndEmbeds() {
        let wikiSource = (0...ObsidianMarkdownCompatibility.maximumInternalLinkCount)
            .map { "[[note-\($0)]]" }
            .joined(separator: " ")
        let renderedWiki = ObsidianMarkdownCompatibility.renderSource(wikiSource)
        XCTAssertEqual(
            renderedWiki.components(separatedBy: "relaybar-wiki://open/").count - 1,
            ObsidianMarkdownCompatibility.maximumInternalLinkCount
        )
        XCTAssertTrue(
            renderedWiki.hasSuffix(
                "[[note-\(ObsidianMarkdownCompatibility.maximumInternalLinkCount)]]"
            )
        )

        let tagSource = (0...ObsidianMarkdownCompatibility.maximumInternalLinkCount)
            .map { "#tag-\($0)" }
            .joined(separator: " ")
        let renderedTags = ObsidianMarkdownCompatibility.renderSource(tagSource)
        XCTAssertEqual(
            renderedTags.components(separatedBy: "relaybar-tag://open/").count - 1,
            ObsidianMarkdownCompatibility.maximumInternalLinkCount
        )
        XCTAssertTrue(
            renderedTags.hasSuffix(
                "#tag-\(ObsidianMarkdownCompatibility.maximumInternalLinkCount)"
            )
        )

        let embedSource = (0...ObsidianMarkdownCompatibility.maximumEmbedCount)
            .map { "![[asset-\($0).png]]" }
            .joined(separator: "\n")
        let renderedEmbeds = ObsidianMarkdownCompatibility.renderSource(embedSource)
        XCTAssertEqual(
            renderedEmbeds.components(separatedBy: "**Embedded file not loaded:**").count - 1,
            ObsidianMarkdownCompatibility.maximumEmbedCount
        )
        XCTAssertTrue(
            renderedEmbeds.hasSuffix(
                "![[asset-\(ObsidianMarkdownCompatibility.maximumEmbedCount).png]]"
            )
        )

        let imageSource = (0...ObsidianMarkdownCompatibility.maximumEmbedCount)
            .map {
                "![asset \($0)](https://example.com/asset-\($0).png)"
            }
            .joined(separator: "\n")
        let renderedImages = ObsidianMarkdownCompatibility.renderSource(imageSource)
        XCTAssertEqual(
            renderedImages.components(separatedBy: "**Image not loaded:**").count - 1,
            ObsidianMarkdownCompatibility.maximumEmbedCount
        )
        XCTAssertTrue(
            renderedImages.hasSuffix(
                "`![asset \(ObsidianMarkdownCompatibility.maximumEmbedCount)]"
                    + "(https://example.com/asset-"
                    + "\(ObsidianMarkdownCompatibility.maximumEmbedCount).png)`"
            )
        )

        let oversizedTarget = String(
            repeating: "a",
            count: ObsidianMarkdownCompatibility.maximumFormulaCharacterCount + 1
        )
        let oversizedWiki = "[[\(oversizedTarget)|label]]"
        XCTAssertEqual(
            ObsidianMarkdownCompatibility.renderSource(oversizedWiki),
            oversizedWiki
        )
    }

    func testCapsAggregateSyntaxHighlightingWithoutHidingCodeOrMermaidSafety() {
        let swiftBlocks = (0...ObsidianMarkdownCompatibility.maximumHighlightedCodeBlockCount)
            .map { index in
                """
                ```swift
                let value\(index) = \(index)
                ```
                """
            }
            .joined(separator: "\n\n")
        let source = swiftBlocks + """


        ```mermaid
        graph TD
          A --> B
        ```
        """

        let rendered = ObsidianMarkdownCompatibility.renderSource(source)

        XCTAssertEqual(
            rendered.components(separatedBy: "```swift").count - 1,
            ObsidianMarkdownCompatibility.maximumHighlightedCodeBlockCount
        )
        XCTAssertTrue(
            rendered.contains(
                "let value\(ObsidianMarkdownCompatibility.maximumHighlightedCodeBlockCount) "
                    + "= \(ObsidianMarkdownCompatibility.maximumHighlightedCodeBlockCount)"
            )
        )
        XCTAssertTrue(rendered.contains("```mermaid"))
        XCTAssertTrue(rendered.contains("A --> B"))
    }
}
