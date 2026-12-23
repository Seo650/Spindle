import Foundation

public struct MarkdownSpan: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        case heading(Int)
        case bold
        case italic
        case code
        case codeBlock
        case listMarker
        case checkbox(done: Bool)
        case quote
        case link
        case tag
        case syntax
    }

    public var kind: Kind
    /// UTF-16 range into the whole text.
    public var range: NSRange

    public init(kind: Kind, range: NSRange) {
        self.kind = kind
        self.range = range
    }
}

public enum MarkdownSpans {
    // Compiled once. The wiki/Markdown link, code and tag patterns are linear on any input.
    // Emphasis is scanned by hand because lazy ".*" style regexes backtrack quadratically.
    private static let codeRegex = try? NSRegularExpression(pattern: "`[^`]+`")
    private static let wikiLinkRegex = try? NSRegularExpression(pattern: #"!?\[\[[^\[\]\n]+\]\]"#)
    private static let markdownLinkRegex = try? NSRegularExpression(pattern: #"!?\[[^\[\]\n]*\]\([^()\n]*\)"#)
    private static let tagRegex = try? NSRegularExpression(pattern: #"(?<!\S)#[\p{L}\p{N}_\-/]+"#)

    public static func spans(in text: String) -> [MarkdownSpan] {
        guard !text.isEmpty else { return [] }
        let ns = text as NSString
        let length = ns.length
        var spans: [MarkdownSpan] = []
        var openFence: (char: unichar, count: Int, blockStart: Int)?
        var lineStart = 0

        while lineStart < length {
            var start = 0
            var end = 0
            var contentsEnd = 0
            ns.getLineStart(&start, end: &end, contentsEnd: &contentsEnd, for: NSRange(location: lineStart, length: 0))
            if end <= lineStart { break }
            let contentRange = NSRange(location: start, length: contentsEnd - start)

            if let fence = openFence {
                if isClosingFence(ns, range: contentRange, char: fence.char, minCount: fence.count) {
                    spans.append(
                        MarkdownSpan(
                            kind: .codeBlock,
                            range: NSRange(location: fence.blockStart, length: contentsEnd - fence.blockStart)
                        )
                    )
                    openFence = nil
                }
                lineStart = end
                continue
            }
            if let fence = fenceOpening(ns, range: contentRange) {
                openFence = (fence.char, fence.count, start)
                lineStart = end
                continue
            }

            collectLineSpans(ns, contentRange: contentRange, into: &spans)
            lineStart = end
        }

        if let fence = openFence {
            spans.append(
                MarkdownSpan(
                    kind: .codeBlock,
                    range: NSRange(location: fence.blockStart, length: length - fence.blockStart)
                )
            )
        }

        return spans.enumerated().sorted { a, b in
            if a.element.range.location != b.element.range.location {
                return a.element.range.location < b.element.range.location
            }
            if a.element.range.length != b.element.range.length {
                return a.element.range.length < b.element.range.length
            }
            return a.offset < b.offset
        }.map(\.element)
    }

    // MARK: - Line helpers

    private static func isSpaceOrTab(_ c: unichar) -> Bool {
        c == 32 || c == 9
    }

    private static func isASCIIDigit(_ c: unichar) -> Bool {
        c >= 48 && c <= 57
    }

    private static func fenceOpening(_ ns: NSString, range: NSRange) -> (char: unichar, count: Int)? {
        let end = range.location + range.length
        var p = range.location
        var spaces = 0
        while p < end, ns.character(at: p) == 32, spaces < 3 {
            p += 1
            spaces += 1
        }
        guard p < end else { return nil }
        let c = ns.character(at: p)
        guard c == 96 || c == 126 else { return nil } // ` or ~
        var q = p
        while q < end, ns.character(at: q) == c { q += 1 }
        let count = q - p
        guard count >= 3 else { return nil }
        return (c, count)
    }

    private static func isClosingFence(_ ns: NSString, range: NSRange, char: unichar, minCount: Int) -> Bool {
        let end = range.location + range.length
        var p = range.location
        var spaces = 0
        while p < end, ns.character(at: p) == 32, spaces < 3 {
            p += 1
            spaces += 1
        }
        var q = p
        while q < end, ns.character(at: q) == char { q += 1 }
        guard q - p >= minCount else { return false }
        while q < end {
            if !isSpaceOrTab(ns.character(at: q)) { return false }
            q += 1
        }
        return true
    }

    private static func intersects(_ r: NSRange, _ ranges: [NSRange]) -> Bool {
        for other in ranges where NSIntersectionRange(r, other).length > 0 {
            return true
        }
        return false
    }

    // MARK: - Per-line spans

    private static func collectLineSpans(_ ns: NSString, contentRange: NSRange, into spans: inout [MarkdownSpan]) {
        guard contentRange.length > 0 else { return }
        let base = contentRange.location
        let contentEnd = base + contentRange.length
        let line = ns.substring(with: contentRange)

        // Heading: whole line, plus the "#" run as syntax.
        var hashes = 0
        while base + hashes < contentEnd, hashes < 7, ns.character(at: base + hashes) == 35 {
            hashes += 1
        }
        if hashes >= 1, hashes <= 6, base + hashes < contentEnd {
            let next = ns.character(at: base + hashes)
            if isSpaceOrTab(next) {
                spans.append(MarkdownSpan(kind: .heading(hashes), range: contentRange))
                spans.append(MarkdownSpan(kind: .syntax, range: NSRange(location: base, length: hashes)))
            }
        }

        if ns.character(at: base) == 62 { // ">"
            spans.append(MarkdownSpan(kind: .quote, range: contentRange))
        }

        // List marker, then an optional checkbox right after it.
        var p = base
        while p < contentEnd, isSpaceOrTab(ns.character(at: p)) { p += 1 }
        var afterMarker = p
        if p < contentEnd {
            let c = ns.character(at: p)
            if (c == 45 || c == 42 || c == 43), p + 1 < contentEnd, isSpaceOrTab(ns.character(at: p + 1)) {
                spans.append(MarkdownSpan(kind: .listMarker, range: NSRange(location: p, length: 1)))
                var q = p + 1
                while q < contentEnd, isSpaceOrTab(ns.character(at: q)) { q += 1 }
                afterMarker = q
            } else if isASCIIDigit(c) {
                var q = p
                while q < contentEnd, isASCIIDigit(ns.character(at: q)) { q += 1 }
                if q < contentEnd, ns.character(at: q) == 46, q + 1 < contentEnd,
                   isSpaceOrTab(ns.character(at: q + 1))
                {
                    spans.append(MarkdownSpan(kind: .listMarker, range: NSRange(location: p, length: q + 1 - p)))
                    var r = q + 1
                    while r < contentEnd, isSpaceOrTab(ns.character(at: r)) { r += 1 }
                    afterMarker = r
                }
            }
        }
        if afterMarker + 3 <= contentEnd,
           ns.character(at: afterMarker) == 91, // [
           ns.character(at: afterMarker + 2) == 93 // ]
        {
            let mid = ns.character(at: afterMarker + 1)
            if mid == 32 || mid == 120 || mid == 88 { // space, x, X
                let following = afterMarker + 3
                if following >= contentEnd || isSpaceOrTab(ns.character(at: following)) {
                    spans.append(
                        MarkdownSpan(
                            kind: .checkbox(done: mid == 120 || mid == 88),
                            range: NSRange(location: afterMarker, length: 3)
                        )
                    )
                }
            }
        }

        let fullRange = NSRange(location: 0, length: contentRange.length)

        // Inline code first: nothing else may be reported inside it.
        var codeRanges: [NSRange] = []
        if line.contains("`"), let regex = codeRegex {
            for match in regex.matches(in: line, options: [], range: fullRange) {
                let r = match.range
                codeRanges.append(r)
                spans.append(MarkdownSpan(kind: .code, range: NSRange(location: base + r.location, length: r.length)))
                spans.append(MarkdownSpan(kind: .syntax, range: NSRange(location: base + r.location, length: 1)))
                spans.append(
                    MarkdownSpan(kind: .syntax, range: NSRange(location: base + r.location + r.length - 1, length: 1))
                )
            }
        }

        // Links (wiki first, then Markdown links that do not overlap them).
        var linkRanges: [NSRange] = []
        if line.contains("]"), let regex = wikiLinkRegex {
            for match in regex.matches(in: line, options: [], range: fullRange) {
                let r = match.range
                if intersects(r, codeRanges) { continue }
                linkRanges.append(r)
                spans.append(MarkdownSpan(kind: .link, range: NSRange(location: base + r.location, length: r.length)))
            }
        }
        if line.contains("]("), let regex = markdownLinkRegex {
            for match in regex.matches(in: line, options: [], range: fullRange) {
                let r = match.range
                if intersects(r, codeRanges) || intersects(r, linkRanges) { continue }
                linkRanges.append(r)
                spans.append(MarkdownSpan(kind: .link, range: NSRange(location: base + r.location, length: r.length)))
            }
        }

        // Bold and italic.
        scanEmphasis(line, base: base, codeRanges: codeRanges, into: &spans)

        // Tags.
        if line.contains("#"), let regex = tagRegex {
            let lineNS = line as NSString
            for match in regex.matches(in: line, options: [], range: fullRange) {
                let r = match.range
                if intersects(r, codeRanges) { continue }
                let token = lineNS.substring(with: NSRange(location: r.location + 1, length: r.length - 1))
                if token.allSatisfy({ $0.isNumber }) { continue }
                spans.append(MarkdownSpan(kind: .tag, range: NSRange(location: base + r.location, length: r.length)))
            }
        }
    }

    /// Linear scan for `**x**`, `__x__`, `*x*` and `_x_` on one line.
    /// Runs of 1 or 2 marker characters act as delimiters; longer runs are ignored.
    private static func scanEmphasis(
        _ line: String,
        base: Int,
        codeRanges: [NSRange],
        into spans: inout [MarkdownSpan]
    ) {
        guard line.contains("*") || line.contains("_") else { return }
        let chars = Array(line)
        let count = chars.count

        // UTF-16 offset of each Character, plus the total length.
        var offsets: [Int] = []
        offsets.reserveCapacity(count + 1)
        var offset = 0
        for ch in chars {
            offsets.append(offset)
            offset += ch.utf16.count
        }
        offsets.append(offset)

        func isWord(_ ch: Character?) -> Bool {
            guard let ch else { return false }
            return ch.isLetter || ch.isNumber || ch == "_"
        }

        var openStack: [(start: Int, length: Int, marker: Character)] = []
        var i = 0
        while i < count {
            let position = offsets[i]
            if let code = codeRanges.first(where: { position >= $0.location && position < $0.location + $0.length }) {
                // A code span breaks any open emphasis, and nothing inside it is scanned.
                openStack.removeAll(keepingCapacity: true)
                let codeEnd = code.location + code.length
                while i < count, offsets[i] < codeEnd { i += 1 }
                continue
            }

            let ch = chars[i]
            if ch == "*" || ch == "_" {
                var j = i
                while j < count, chars[j] == ch { j += 1 }
                let runLength = j - i
                let previous: Character? = i > 0 ? chars[i - 1] : nil
                let next: Character? = j < count ? chars[j] : nil
                let previousIsSpace = previous == nil || (previous?.isWhitespace ?? false)
                let nextIsSpace = next == nil || (next?.isWhitespace ?? false)

                var canOpen = !nextIsSpace
                var canClose = !previousIsSpace
                if ch == "_" {
                    // Underscores do not open or close inside words.
                    if isWord(previous) { canOpen = false }
                    if isWord(next) { canClose = false }
                }

                if runLength == 1 || runLength == 2 {
                    if canClose, let openerIndex = openStack.lastIndex(where: { $0.marker == ch && $0.length == runLength }) {
                        let opener = openStack[openerIndex]
                        openStack.removeSubrange(openerIndex...)
                        let start = offsets[opener.start]
                        let end = offsets[j]
                        let r = NSRange(location: base + start, length: end - start)
                        let kind: MarkdownSpan.Kind = runLength == 2 ? .bold : .italic
                        appendEmphasis(kind, r, markerLength: runLength, base: 0, into: &spans)
                    } else if canOpen {
                        openStack.append((i, runLength, ch))
                    }
                }
                i = j
                continue
            }
            i += 1
        }
    }

    private static func appendEmphasis(
        _ kind: MarkdownSpan.Kind,
        _ r: NSRange,
        markerLength: Int,
        base: Int,
        into spans: inout [MarkdownSpan]
    ) {
        spans.append(MarkdownSpan(kind: kind, range: NSRange(location: base + r.location, length: r.length)))
        spans.append(
            MarkdownSpan(kind: .syntax, range: NSRange(location: base + r.location, length: markerLength))
        )
        spans.append(
            MarkdownSpan(
                kind: .syntax,
                range: NSRange(location: base + r.location + r.length - markerLength, length: markerLength)
            )
        )
    }
}
