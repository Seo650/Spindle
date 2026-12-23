import Foundation

public enum NoteText {
    // MARK: - Public API

    public static func isBlank(_ text: String) -> Bool {
        text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// "2026-12-23": ASCII digits, Gregorian, in `calendar.timeZone`.
    public static func dayString(_ date: Date, calendar: Calendar) -> String {
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = calendar.timeZone
        let parts = gregorian.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    /// File name stem (no ".md") from the first non-empty line after any front matter,
    /// or "Note yyyy-MM-dd HH.mm" when nothing usable remains.
    public static func title(for text: String, now: Date, calendar: Calendar) -> String {
        var lines = splitLines(text)
        while let first = lines.first, first.trimmingCharacters(in: .whitespaces).isEmpty {
            lines.removeFirst()
        }
        if let close = frontMatterClosingIndex(lines) {
            lines.removeFirst(close + 1)
        }

        let firstNonEmpty = lines.first { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        var cleaned = ""
        if let line = firstNonEmpty {
            cleaned = cleanTitleLine(line)
        }
        if cleaned.isEmpty {
            cleaned = "Note \(dayString(now, calendar: calendar)) \(clockString(now, calendar: calendar))"
        }
        return cleaned
    }

    /// Final file content for a new note.
    public static func newNote(text: String, addDate: Bool, now: Date, calendar: Calendar) -> String {
        let normalized = normalizeText(text)
        let body = normalized + "\n"
        if addDate && !hasFrontMatter(normalized) {
            return "---\ndate: \(dayString(now, calendar: calendar))\n---\n\n" + body
        }
        return body
    }

    /// What to append at the end of `existing`.
    public static func appendix(existing: String, text: String, headingSuffix: String, now: Date, calendar: Calendar) -> String {
        let usesCRLF = existing.contains("\r\n")
        let nl = usesCRLF ? "\r\n" : "\n"

        let separator: String
        if existing.isEmpty {
            separator = ""
        } else if existing.hasSuffix(nl + nl) {
            separator = ""
        } else if existing.hasSuffix(nl) {
            separator = nl
        } else {
            separator = nl + nl
        }

        let today = dayString(now, calendar: calendar)
        var out = separator
        if tailDay(of: existing) != today {
            let suffix = headingSuffix.isEmpty ? "" : " " + headingSuffix
            out += "### \(today)\(suffix)" + nl
        }
        let body = normalizeText(text)
        out += (usesCRLF ? body.replacingOccurrences(of: "\n", with: "\r\n") : body) + nl
        return out
    }

    // MARK: - Text normalization

    /// Lines without terminators. "\r\n", "\n" and "\r" each end a line;
    /// a final terminator does not add an extra empty line.
    private static func splitLines(_ text: String) -> [String] {
        var lines: [String] = []
        var current = String.UnicodeScalarView()
        // Scalars, because "\r\n" is a single Character in Swift.
        let scalars = text.unicodeScalars
        var index = scalars.startIndex
        while index < scalars.endIndex {
            let scalar = scalars[index]
            if scalar == "\r" {
                lines.append(String(current))
                current = String.UnicodeScalarView()
                let next = scalars.index(after: index)
                if next < scalars.endIndex, scalars[next] == "\n" {
                    index = scalars.index(after: next)
                } else {
                    index = next
                }
            } else if scalar == "\n" {
                lines.append(String(current))
                current = String.UnicodeScalarView()
                index = scalars.index(after: index)
            } else {
                current.append(scalar)
                index = scalars.index(after: index)
            }
        }
        if !current.isEmpty { lines.append(String(current)) }
        return lines
    }

    private static func frontMatterClosingIndex(_ lines: [String]) -> Int? {
        guard lines.first == "---" else { return nil }
        for i in 1..<lines.count where lines[i] == "---" {
            return i
        }
        return nil
    }

    private static func hasFrontMatter(_ normalized: String) -> Bool {
        frontMatterClosingIndex(splitLines(normalized)) != nil
    }

    /// LF line endings, no leading blank lines, no trailing whitespace or newlines.
    private static func normalizeText(_ text: String) -> String {
        let lf = text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        let lines = lf.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        var start = 0
        while start < lines.count && lines[start].trimmingCharacters(in: .whitespaces).isEmpty {
            start += 1
        }
        var rest = lines[start...].joined(separator: "\n")
        while let last = rest.last, last.isWhitespace {
            rest.removeLast()
        }
        return rest
    }

    private static func clockString(_ date: Date, calendar: Calendar) -> String {
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = calendar.timeZone
        let parts = gregorian.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d.%02d", parts.hour ?? 0, parts.minute ?? 0)
    }

    // MARK: - Title cleaning

    private static let wikiLinkRegex = try? NSRegularExpression(pattern: #"!?\[\[([^\[\]]*?)\]\]"#)
    private static let markdownLinkRegex = try? NSRegularExpression(pattern: #"\[([^\[\]]*)\]\([^()]*\)"#)

    private static let forbiddenScalars: Set<Unicode.Scalar> = [
        "\\", "/", ":", "*", "?", "\"", "<", ">", "|", "#", "^", "[", "]",
    ]

    private static func cleanTitleLine(_ line: String) -> String {
        var s = stripLeadingMarkdown(line)
        s = cleanInlineMarkup(s)
        s = replaceForbiddenWithSpaces(s)
        s = s.split(separator: " ", omittingEmptySubsequences: true).joined(separator: " ")
        s = trimEdges(s)
        s = s.precomposedStringWithCanonicalMapping
        s = truncate(s)
        s = trimEdges(s)
        return s
    }

    /// Strips leading headings, quotes, list markers and checkboxes until nothing changes.
    private static func stripLeadingMarkdown(_ input: String) -> String {
        var s = Substring(input)
        while true {
            let before = s
            s = s.drop(while: { $0 == " " || $0 == "\t" })
            if let end = headingPrefixEnd(s) {
                s = s[end...]
            } else if s.first == ">" {
                s = s.dropFirst()
            } else if s.hasPrefix("- ") || s.hasPrefix("* ") || s.hasPrefix("+ ") {
                s = s.dropFirst(2)
            } else if let end = orderedListPrefixEnd(s) {
                s = s[end...]
            } else if s.hasPrefix("[ ] ") || s.hasPrefix("[x] ") || s.hasPrefix("[X] ") {
                s = s.dropFirst(4)
            }
            if s == before { break }
        }
        return String(s)
    }

    /// Index after 1...6 "#" that are followed by a space or tab.
    private static func headingPrefixEnd(_ s: Substring) -> Substring.Index? {
        var index = s.startIndex
        var count = 0
        while index < s.endIndex, s[index] == "#", count < 7 {
            count += 1
            index = s.index(after: index)
        }
        guard count >= 1, count <= 6, index < s.endIndex else { return nil }
        let next = s[index]
        guard next == " " || next == "\t" else { return nil }
        return index
    }

    /// Index after "\d+\. " (digits, period, space/tab).
    private static func orderedListPrefixEnd(_ s: Substring) -> Substring.Index? {
        var index = s.startIndex
        var digits = 0
        while index < s.endIndex, let scalar = s[index].unicodeScalars.first,
              s[index].unicodeScalars.count == 1, scalar.value >= 48, scalar.value <= 57 {
            digits += 1
            index = s.index(after: index)
        }
        guard digits > 0, index < s.endIndex, s[index] == "." else { return nil }
        let afterDot = s.index(after: index)
        guard afterDot < s.endIndex, s[afterDot] == " " || s[afterDot] == "\t" else { return nil }
        return s.index(after: afterDot)
    }

    private static func cleanInlineMarkup(_ input: String) -> String {
        var s = replacingMatches(wikiLinkRegex, in: input) { groups in
            let inner = groups.first ?? ""
            if let bar = inner.firstIndex(of: "|") {
                return String(inner[inner.index(after: bar)...])
            }
            return inner
        }
        s = replacingMatches(markdownLinkRegex, in: s) { groups in
            groups.first ?? ""
        }
        for marker in ["**", "__", "~~", "==", "`"] {
            s = s.replacingOccurrences(of: marker, with: "")
        }
        return s
    }

    private static func replacingMatches(
        _ regex: NSRegularExpression?,
        in input: String,
        transform: ([String]) -> String
    ) -> String {
        guard let regex else { return input }
        let ns = input as NSString
        let matches = regex.matches(in: input, options: [], range: NSRange(location: 0, length: ns.length))
        guard !matches.isEmpty else { return input }

        var result = ""
        var cursor = 0
        for match in matches {
            let range = match.range
            if range.location > cursor {
                result += ns.substring(with: NSRange(location: cursor, length: range.location - cursor))
            }
            var groups: [String] = []
            if match.numberOfRanges > 1 {
                for i in 1..<match.numberOfRanges {
                    let r = match.range(at: i)
                    groups.append(r.location == NSNotFound ? "" : ns.substring(with: r))
                }
            }
            result += transform(groups)
            cursor = range.location + range.length
        }
        if cursor < ns.length {
            result += ns.substring(with: NSRange(location: cursor, length: ns.length - cursor))
        }
        return result
    }

    private static func replaceForbiddenWithSpaces(_ input: String) -> String {
        var mapped = String.UnicodeScalarView()
        for scalar in input.unicodeScalars {
            if forbiddenScalars.contains(scalar)
                || scalar.properties.generalCategory == .control
                || scalar.properties.isWhitespace
            {
                mapped.append(" ")
            } else {
                mapped.append(scalar)
            }
        }
        return String(mapped)
    }

    /// Trim whitespace and leading dots, trailing dots/spaces, until stable.
    private static func trimEdges(_ input: String) -> String {
        var s = Substring(input)
        while true {
            let before = s
            s = s.drop(while: { $0 == " " || $0 == "\t" })
            s = s.drop(while: { $0 == "." })
            while let last = s.last, last == "." || last == " " {
                s = s.dropLast()
            }
            if s == before { break }
        }
        return String(s)
    }

    /// At most 60 Characters and 180 UTF-8 bytes, never splitting a Character.
    private static func truncate(_ input: String) -> String {
        var result = ""
        var characters = 0
        var bytes = 0
        for ch in input {
            if characters >= 60 { break }
            let size = ch.utf8.count
            if bytes + size > 180 { break }
            result.append(ch)
            characters += 1
            bytes += size
        }
        return result
    }

    // MARK: - Tail day detection

    private static func tailDay(of existing: String) -> String? {
        let lines = splitLines(existing)
        var lastHeadingDay: String?
        var fence: (char: Character, count: Int)?

        for line in lines {
            if let open = fence {
                if isClosingFence(line, char: open.char, minCount: open.count) {
                    fence = nil
                }
                continue
            }
            if let open = openingFence(line) {
                fence = open
                continue
            }
            if let day = headingDate(in: line) {
                lastHeadingDay = day
            }
        }
        if let lastHeadingDay { return lastHeadingDay }
        return frontMatterDate(in: lines)
    }

    private static func openingFence(_ line: String) -> (char: Character, count: Int)? {
        var index = line.startIndex
        var spaces = 0
        while index < line.endIndex, line[index] == " ", spaces < 3 {
            spaces += 1
            index = line.index(after: index)
        }
        guard index < line.endIndex else { return nil }
        let ch = line[index]
        guard ch == "`" || ch == "~" else { return nil }
        var count = 0
        while index < line.endIndex, line[index] == ch {
            count += 1
            index = line.index(after: index)
        }
        guard count >= 3 else { return nil }
        return (ch, count)
    }

    private static func isClosingFence(_ line: String, char: Character, minCount: Int) -> Bool {
        var index = line.startIndex
        var spaces = 0
        while index < line.endIndex, line[index] == " ", spaces < 3 {
            spaces += 1
            index = line.index(after: index)
        }
        var count = 0
        while index < line.endIndex, line[index] == char {
            count += 1
            index = line.index(after: index)
        }
        guard count >= minCount else { return false }
        while index < line.endIndex {
            let ch = line[index]
            if ch != " " && ch != "\t" { return false }
            index = line.index(after: index)
        }
        return true
    }

    /// `^#{1,6} (\d{4}-\d{2}-\d{2})\b`
    private static func headingDate(in line: String) -> String? {
        var index = line.startIndex
        var hashes = 0
        while index < line.endIndex, line[index] == "#", hashes < 7 {
            hashes += 1
            index = line.index(after: index)
        }
        guard hashes >= 1, hashes <= 6, index < line.endIndex, line[index] == " " else { return nil }
        index = line.index(after: index)
        let rest = line[index...]
        guard rest.count >= 10 else { return nil }
        let candidate = String(rest.prefix(10))
        guard isDateString(candidate) else { return nil }
        let after = line.index(index, offsetBy: 10)
        if after < line.endIndex {
            let next = line[after]
            if next.isLetter || next.isNumber || next == "_" { return nil }
        }
        return candidate
    }

    private static func isDateString(_ s: String) -> Bool {
        let bytes = Array(s.utf8)
        guard bytes.count == 10 else { return false }
        for (i, b) in bytes.enumerated() {
            if i == 4 || i == 7 {
                if b != 45 { return false } // '-'
            } else if b < 48 || b > 57 {
                return false
            }
        }
        return true
    }

    private static func frontMatterDate(in lines: [String]) -> String? {
        guard let close = frontMatterClosingIndex(lines) else { return nil }
        for i in 1..<close {
            let line = lines[i]
            guard line.hasPrefix("date:") else { continue }
            var value = String(line.dropFirst("date:".count)).trimmingCharacters(in: .whitespaces)
            if value.count >= 2 {
                let first = value.first
                let last = value.last
                if (first == "\"" && last == "\"") || (first == "'" && last == "'") {
                    value = String(value.dropFirst().dropLast()).trimmingCharacters(in: .whitespaces)
                }
            }
            let candidate = String(value.prefix(10))
            return isDateString(candidate) ? candidate : nil
        }
        return nil
    }
}
