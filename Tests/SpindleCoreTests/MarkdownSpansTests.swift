import Foundation
import Testing
@testable import SpindleCore

private func spans(_ text: String, _ kind: MarkdownSpan.Kind) -> [MarkdownSpan] {
    MarkdownSpans.spans(in: text).filter { $0.kind == kind }
}

private func allHeadingSpans(_ text: String) -> [MarkdownSpan] {
    MarkdownSpans.spans(in: text).filter {
        if case .heading = $0.kind { return true }
        return false
    }
}

private func range(of needle: String, in text: String) -> NSRange {
    (text as NSString).range(of: needle)
}

private func substring(_ text: String, _ range: NSRange) -> String {
    (text as NSString).substring(with: range)
}

@Suite("MarkdownSpans")
struct MarkdownSpansTests {
    @Test func headingSpans() {
        let text = "# Title\n\n###### Six\n####### Seven"
        #expect(allHeadingSpans(text) == [
            MarkdownSpan(kind: .heading(1), range: NSRange(location: 0, length: 7)),
            MarkdownSpan(kind: .heading(6), range: NSRange(location: 9, length: 10)),
        ])
        #expect(spans(text, .syntax) == [
            MarkdownSpan(kind: .syntax, range: NSRange(location: 0, length: 1)),
            MarkdownSpan(kind: .syntax, range: NSRange(location: 9, length: 6)),
        ])
        // Never a tag for a heading's "#".
        #expect(spans(text, .tag).isEmpty)
    }

    @Test func quoteSpansWholeLine() {
        let text = "> quote here\nnormal\n>> nested"
        #expect(spans(text, .quote) == [
            MarkdownSpan(kind: .quote, range: range(of: "> quote here", in: text)),
            MarkdownSpan(kind: .quote, range: range(of: ">> nested", in: text)),
        ])
    }

    @Test func listMarkerSpans() {
        #expect(spans("- one", .listMarker) == [MarkdownSpan(kind: .listMarker, range: NSRange(location: 0, length: 1))])
        #expect(spans("* two", .listMarker) == [MarkdownSpan(kind: .listMarker, range: NSRange(location: 0, length: 1))])
        #expect(spans("+ three", .listMarker) == [MarkdownSpan(kind: .listMarker, range: NSRange(location: 0, length: 1))])
        #expect(spans("1. four", .listMarker) == [MarkdownSpan(kind: .listMarker, range: NSRange(location: 0, length: 2))])
        #expect(spans("12. five", .listMarker) == [MarkdownSpan(kind: .listMarker, range: NSRange(location: 0, length: 3))])
        #expect(spans("  - indented", .listMarker) == [MarkdownSpan(kind: .listMarker, range: NSRange(location: 2, length: 1))])
        #expect(spans("-not a marker", .listMarker).isEmpty)
        #expect(spans("word - not marker", .listMarker).isEmpty)
    }

    @Test func checkboxSpans() {
        let open = "- [ ] todo"
        #expect(spans(open, .checkbox(done: false)) == [MarkdownSpan(kind: .checkbox(done: false), range: NSRange(location: 2, length: 3))])
        #expect(spans(open, .listMarker) == [MarkdownSpan(kind: .listMarker, range: NSRange(location: 0, length: 1))])

        #expect(spans("- [x] done", .checkbox(done: true)) == [MarkdownSpan(kind: .checkbox(done: true), range: NSRange(location: 2, length: 3))])
        #expect(spans("- [X] done", .checkbox(done: true)) == [MarkdownSpan(kind: .checkbox(done: true), range: NSRange(location: 2, length: 3))])
        #expect(spans("1. [ ] numbered", .checkbox(done: false)) == [MarkdownSpan(kind: .checkbox(done: false), range: NSRange(location: 3, length: 3))])
        #expect(spans("- [ ]", .checkbox(done: false)) == [MarkdownSpan(kind: .checkbox(done: false), range: NSRange(location: 2, length: 3))])
        #expect(spans("plain [ ] box", .checkbox(done: false)).isEmpty)
        #expect(spans("- [y] nope", .checkbox(done: false)).isEmpty)
        #expect(spans("- [y] nope", .checkbox(done: true)).isEmpty)
    }

    @Test func boldSpansWithStarAndUnderscore() {
        let star = "a **bold** b"
        #expect(spans(star, .bold) == [MarkdownSpan(kind: .bold, range: range(of: "**bold**", in: star))])
        #expect(spans(star, .syntax) == [
            MarkdownSpan(kind: .syntax, range: range(of: "**", in: star)),
            MarkdownSpan(kind: .syntax, range: NSRange(location: range(of: "**bold**", in: star).location + 6, length: 2)),
        ])
        #expect(spans(star, .italic).isEmpty)

        let under = "say __bold__ now"
        #expect(spans(under, .bold) == [MarkdownSpan(kind: .bold, range: range(of: "__bold__", in: under))])
        #expect(spans(under, .italic).isEmpty)

        #expect(spans("** spaced **", .bold).isEmpty)
        #expect(spans("foo__bar__baz", .bold).isEmpty)
        #expect(spans("** unbounded", .bold).isEmpty)
    }

    @Test func italicSpans() {
        let star = "an *italic* word"
        let starRange = range(of: "*italic*", in: star)
        #expect(spans(star, .italic) == [MarkdownSpan(kind: .italic, range: starRange)])
        #expect(spans(star, .syntax) == [
            MarkdownSpan(kind: .syntax, range: NSRange(location: starRange.location, length: 1)),
            MarkdownSpan(kind: .syntax, range: NSRange(location: starRange.location + 7, length: 1)),
        ])

        let under = "an _italic_ word"
        #expect(spans(under, .italic) == [MarkdownSpan(kind: .italic, range: range(of: "_italic_", in: under))])
        #expect(spans(under, .bold).isEmpty)

        #expect(spans("*a*", .italic) == [MarkdownSpan(kind: .italic, range: NSRange(location: 0, length: 3))])
        #expect(spans("a*b*c", .italic) == [MarkdownSpan(kind: .italic, range: NSRange(location: 1, length: 3))])
        // Underscore does not start or end inside a word.
        #expect(spans("snake_case_name", .italic).isEmpty)
        #expect(spans("a_b_", .italic).isEmpty)
        #expect(spans("* not italic *", .italic).isEmpty)
    }

    @Test func boldAndItalicNesting() {
        let text = "**bold *it* inside**"
        #expect(spans(text, .bold) == [MarkdownSpan(kind: .bold, range: NSRange(location: 0, length: 20))])
        #expect(spans(text, .italic) == [MarkdownSpan(kind: .italic, range: NSRange(location: 7, length: 4))])
    }

    @Test func codeSpan() {
        let text = "run `swift build` now"
        let codeRange = range(of: "`swift build`", in: text)
        #expect(spans(text, .code) == [MarkdownSpan(kind: .code, range: codeRange)])
        #expect(spans(text, .syntax) == [
            MarkdownSpan(kind: .syntax, range: NSRange(location: codeRange.location, length: 1)),
            MarkdownSpan(kind: .syntax, range: NSRange(location: codeRange.location + codeRange.length - 1, length: 1)),
        ])
    }

    @Test func nothingIsReportedInsideInlineCode() {
        let text = "see `**not bold** _not italic_ #notatag [[not a link]](x)` end"
        let codeRange = range(of: "`**not bold** _not italic_ #notatag [[not a link]](x)`", in: text)
        #expect(spans(text, .code) == [MarkdownSpan(kind: .code, range: codeRange)])
        #expect(spans(text, .bold).isEmpty)
        #expect(spans(text, .italic).isEmpty)
        #expect(spans(text, .tag).isEmpty)
        #expect(spans(text, .link).isEmpty)
        #expect(spans(text, .syntax).count == 2)
    }

    @Test func codeBlockSpanAndNothingInside() {
        let text = "before\n```swift\nlet x = 1 // #tag **bold**\n## 2026-12-23\n- [ ] item\n```\nafter #tail"
        let open = range(of: "```swift", in: text)
        let close = range(of: "```\nafter", in: text)
        let expected = NSRange(location: open.location, length: close.location + 3 - open.location)
        #expect(spans(text, .codeBlock) == [MarkdownSpan(kind: .codeBlock, range: expected)])
        #expect(substring(text, expected).hasPrefix("```swift"))
        #expect(substring(text, expected).hasSuffix("```"))
        #expect(allHeadingSpans(text).isEmpty)
        #expect(spans(text, .listMarker).isEmpty)
        #expect(spans(text, .checkbox(done: false)).isEmpty)
        #expect(spans(text, .bold).isEmpty)
        #expect(spans(text, .syntax).isEmpty)
        // Outside the block, the tag is still found.
        #expect(spans(text, .tag) == [MarkdownSpan(kind: .tag, range: range(of: "#tail", in: text))])
    }

    @Test func codeBlockTildeAndUnclosed() {
        let tilde = "~~~\ncode\n~~~\ntext"
        #expect(spans(tilde, .codeBlock) == [MarkdownSpan(kind: .codeBlock, range: NSRange(location: 0, length: 12))])

        let unclosed = "```\n# Heading\n**bold**"
        let unclosedLength = (unclosed as NSString).length
        #expect(spans(unclosed, .codeBlock) == [MarkdownSpan(kind: .codeBlock, range: NSRange(location: 0, length: unclosedLength))])
        #expect(allHeadingSpans(unclosed).isEmpty)
        #expect(spans(unclosed, .bold).isEmpty)

        // A different fence character does not close the block.
        let mixed = "```\n~~~\nnot closing\n```\n# H"
        let closeRange = range(of: "```\n# H", in: mixed)
        #expect(spans(mixed, .codeBlock) == [MarkdownSpan(kind: .codeBlock, range: NSRange(location: 0, length: closeRange.location + 3))])
        #expect(allHeadingSpans(mixed).map(\.kind) == [.heading(1)])
    }

    @Test func linkSpans() {
        let wiki = "see [[Page]] and [[Page|Alias]] and ![[image.png]]"
        #expect(spans(wiki, .link) == [
            MarkdownSpan(kind: .link, range: range(of: "[[Page]]", in: wiki)),
            MarkdownSpan(kind: .link, range: range(of: "[[Page|Alias]]", in: wiki)),
            MarkdownSpan(kind: .link, range: range(of: "![[image.png]]", in: wiki)),
        ])

        let markdown = "see [text](https://example.com) and ![alt](pic.png)"
        #expect(spans(markdown, .link) == [
            MarkdownSpan(kind: .link, range: range(of: "[text](https://example.com)", in: markdown)),
            MarkdownSpan(kind: .link, range: range(of: "![alt](pic.png)", in: markdown)),
        ])
    }

    @Test func tagSpans() {
        #expect(spans("#tag", .tag) == [MarkdownSpan(kind: .tag, range: NSRange(location: 0, length: 4))])
        #expect(spans("x #한글태그 y", .tag) == [MarkdownSpan(kind: .tag, range: NSRange(location: 2, length: 5))])
        #expect(spans("日本語 #タグ", .tag) == [MarkdownSpan(kind: .tag, range: NSRange(location: 4, length: 3))])

        let complex = "a #tag/with-dash_and_1 end"
        #expect(spans(complex, .tag) == [MarkdownSpan(kind: .tag, range: range(of: "#tag/with-dash_and_1", in: complex))])

        #expect(spans("#123", .tag).isEmpty)
        #expect(spans("#123a", .tag) == [MarkdownSpan(kind: .tag, range: NSRange(location: 0, length: 5))])
        #expect(spans("a#tag", .tag).isEmpty)
        #expect(spans("##heading", .tag).isEmpty)
        #expect(spans("# heading", .tag).isEmpty)
        #expect(spans("# ", .tag).isEmpty)

        let punctuated = "#tag."
        #expect(spans(punctuated, .tag) == [MarkdownSpan(kind: .tag, range: NSRange(location: 0, length: 4))])
    }

    @Test func utf16OffsetsWithEmojiAndHangul() {
        let text = "😀 **굵게** #태그"
        let expected = MarkdownSpans.spans(in: text)
        #expect(expected == [
            MarkdownSpan(kind: .syntax, range: NSRange(location: 3, length: 2)),
            MarkdownSpan(kind: .bold, range: NSRange(location: 3, length: 6)),
            MarkdownSpan(kind: .syntax, range: NSRange(location: 7, length: 2)),
            MarkdownSpan(kind: .tag, range: NSRange(location: 10, length: 3)),
        ])
        #expect(substring(text, NSRange(location: 3, length: 6)) == "**굵게**")
        #expect(substring(text, NSRange(location: 10, length: 3)) == "#태그")
    }

    @Test func spansAreSortedByLocation() {
        let text = "# Title **bold** `code` #tag\n- [x] [[link]] _it_\n> quote [t](u)\n```\ncode\n```"
        let all = MarkdownSpans.spans(in: text)
        let locations = all.map(\.range.location)
        #expect(locations == locations.sorted())
        #expect(Set(all.map { "\($0.kind)" }).count >= 8)
    }

    @Test func everyKindIsProduced() {
        let text = "# H\n> q\n- [ ] **b** _i_ `c` [[l]] #t\n```\nblock\n```"
        let all = MarkdownSpans.spans(in: text)
        #expect(all.contains { $0.kind == .heading(1) })
        #expect(all.contains { $0.kind == .quote })
        #expect(all.contains { $0.kind == .listMarker })
        #expect(all.contains { $0.kind == .checkbox(done: false) })
        #expect(all.contains { $0.kind == .bold })
        #expect(all.contains { $0.kind == .italic })
        #expect(all.contains { $0.kind == .code })
        #expect(all.contains { $0.kind == .codeBlock })
        #expect(all.contains { $0.kind == .link })
        #expect(all.contains { $0.kind == .tag })
        #expect(all.contains { $0.kind == .syntax })
    }

    @Test func emptyTextHasNoSpans() {
        #expect(MarkdownSpans.spans(in: "").isEmpty)
    }

    @Test func speedOnTwentyThousandCharacters() {
        let block = """
        # Heading with **bold** and `code` #tag

        A paragraph with _italic_, [[Wiki Link]], [md link](https://example.com/a/b), and **strong text** here.
        - [ ] task one with `inline` code
        - [x] done item *emph*
        > quote line with more words to fill up the line nicely

        ```swift
        let value = "code block inside text"
        // ## not a heading 2026-12-23
        ```

        """
        var document = ""
        while document.utf16.count < 20_000 {
            document += block
        }
        let text = document

        _ = MarkdownSpans.spans(in: text) // warm up

        var totalNanoseconds: UInt64 = 0
        var spanCount = 0
        let runs = 5
        for _ in 0..<runs {
            let start = DispatchTime.now().uptimeNanoseconds
            spanCount = MarkdownSpans.spans(in: text).count
            totalNanoseconds += DispatchTime.now().uptimeNanoseconds - start
        }
        let averageMilliseconds = Double(totalNanoseconds) / Double(runs) / 1_000_000
        #expect(spanCount > 0)
        #expect(averageMilliseconds < 50, "average \(averageMilliseconds) ms")
    }
}
