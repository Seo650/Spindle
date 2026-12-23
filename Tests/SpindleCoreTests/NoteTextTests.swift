import Foundation
import Testing
@testable import SpindleCore

private let tokyoCalendar: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    if let tz = TimeZone(identifier: "Asia/Tokyo") {
        calendar.timeZone = tz
    }
    return calendar
}()

private func makeDate(_ year: Int, _ month: Int, _ day: Int, _ hour: Int, _ minute: Int) -> Date {
    let components = DateComponents(year: year, month: month, day: day, hour: hour, minute: minute, second: 0)
    return tokyoCalendar.date(from: components) ?? Date(timeIntervalSince1970: 0)
}

private let fixedNow = makeDate(2026, 12, 23, 14, 5)

private func title(_ text: String) -> String {
    NoteText.title(for: text, now: fixedNow, calendar: tokyoCalendar)
}

private func appendix(_ existing: String, _ text: String, suffix: String = "내용추가") -> String {
    NoteText.appendix(existing: existing, text: text, headingSuffix: suffix, now: fixedNow, calendar: tokyoCalendar)
}

@Suite("NoteText")
struct NoteTextTests {
    @Test func dayStringUsesGregorianInCalendarTimeZone() {
        #expect(NoteText.dayString(fixedNow, calendar: tokyoCalendar) == "2026-12-23")

        let earlyMorning = makeDate(2026, 12, 23, 0, 30)
        #expect(NoteText.dayString(earlyMorning, calendar: tokyoCalendar) == "2026-12-23")

        var utc = Calendar(identifier: .gregorian)
        if let tz = TimeZone(identifier: "UTC") { utc.timeZone = tz }
        #expect(NoteText.dayString(earlyMorning, calendar: utc) == "2026-12-22")

        var japanese = Calendar(identifier: .japanese)
        japanese.timeZone = tokyoCalendar.timeZone
        #expect(NoteText.dayString(fixedNow, calendar: japanese) == "2026-12-23")
    }

    @Test func isBlank() {
        #expect(NoteText.isBlank(""))
        #expect(NoteText.isBlank("  \n\t\r\n "))
        #expect(!NoteText.isBlank(" a "))
    }

    // MARK: Title rules

    @Test func titleUsesFirstNonEmptyLine() {
        #expect(title("Hello world") == "Hello world")
        #expect(title("\n\n   \nSecond line\nThird line") == "Second line")
        #expect(title("  padded  ") == "padded")
    }

    @Test func titleStripsLeadingMarkdown() {
        #expect(title("# Heading") == "Heading")
        #expect(title("###### Level six") == "Level six")
        #expect(title("> Quoted") == "Quoted")
        #expect(title("> > Nested quote") == "Nested quote")
        #expect(title("- dash item") == "dash item")
        #expect(title("* star item") == "star item")
        #expect(title("+ plus item") == "plus item")
        #expect(title("1. ordered") == "ordered")
        #expect(title("12. ordered") == "ordered")
        #expect(title("- [ ] task open") == "task open")
        #expect(title("[x] task done") == "task done")
        #expect(title("> - [ ] ## hi") == "hi")
        #expect(title("### Heading ###") == "Heading")
    }

    @Test func titleKeepsTagLineText() {
        #expect(title("#idea about x") == "idea about x")
        #expect(title("####### seven hashes") == "seven hashes")
    }

    @Test func titleHandlesLinksAndEmphasis() {
        #expect(title("[[a|b]]") == "b")
        #expect(title("[[a]]") == "a")
        #expect(title("![[a]]") == "a")
        #expect(title("![[a|b]]") == "b")
        #expect(title("[text](https://example.com/page)") == "text")
        #expect(title("**bold** and __also bold__") == "bold and also bold")
        #expect(title("~~strike~~ and ==mark==") == "strike and mark")
        #expect(title("`code` here") == "code here")
        #expect(title("- [[note|Shown title]] with **bold**") == "Shown title with bold")
    }

    @Test func titleReplacesForbiddenCharactersAndControlCharacters() {
        #expect(title("a\\b/c:d*e?f\"g<h>i|j#k^l[m]n") == "a b c d e f g h i j k l m n")
        #expect(title("a\tb\u{0007}c\u{0001}d") == "a b c d")
        #expect(title("a     b\t\tc") == "a b c")
    }

    @Test func titleTrimsDotsAndSpaces() {
        #expect(title("...hidden") == "hidden")
        #expect(title(".. spaced dot") == "spaced dot")
        #expect(title("name...") == "name")
        #expect(title("name . . ") == "name")
        #expect(title("  ..dots and spaces..  ") == "dots and spaces")
    }

    @Test func titleSkipsFrontMatter() {
        let text = "---\ntitle: Ignored\ntags: [a, b]\n---\n\n# Real title\nbody"
        #expect(title(text) == "Real title")
        #expect(title("\n---\ntitle: Ignored\n---\nReal after blank") == "Real after blank")
    }

    @Test func titleFallbackWhenNothingUsable() {
        #expect(title("   \n\n") == "Note 2026-12-23 14.05")
        #expect(title("###") == "Note 2026-12-23 14.05")
        #expect(title("[[|]]") == "Note 2026-12-23 14.05")
        #expect(title("---\ntags: [a]\n---\n") == "Note 2026-12-23 14.05")

        let morning = makeDate(2026, 12, 23, 9, 7)
        #expect(NoteText.title(for: "", now: morning, calendar: tokyoCalendar) == "Note 2026-12-23 09.07")
    }

    @Test func titleIsNFC() {
        let nfd = "한글 제목".decomposedStringWithCanonicalMapping
        let nfc = "한글 제목".precomposedStringWithCanonicalMapping
        let result = title(nfd)
        #expect(Array(result.utf8) == Array(nfc.utf8))
    }

    @Test func titleTruncatesToSixtyCharacters() {
        let result = title(String(repeating: "a", count: 70))
        #expect(result == String(repeating: "a", count: 60))

        let korean = title(String(repeating: "가", count: 70))
        #expect(korean == String(repeating: "가", count: 60))
        #expect(korean.utf8.count == 180)
    }

    @Test func titleTruncatesTo180UTF8BytesWithoutSplittingCharacters() {
        let emoji = title(String(repeating: "😀", count: 70))
        #expect(emoji == String(repeating: "😀", count: 45))
        #expect(emoji.utf8.count == 180)

        let mixed = title(String(repeating: "a", count: 59) + String(repeating: "😀", count: 5))
        #expect(mixed == String(repeating: "a", count: 59) + "😀")

        let hangulAndEmoji = title(String(repeating: "한", count: 59) + String(repeating: "😀", count: 3))
        #expect(hangulAndEmoji == String(repeating: "한", count: 59))
        #expect(hangulAndEmoji.utf8.count == 59 * 3)

        let fitsEmoji = title(String(repeating: "한", count: 58) + String(repeating: "😀", count: 3))
        #expect(fitsEmoji == String(repeating: "한", count: 58) + "😀")
        #expect(fitsEmoji.utf8.count == 58 * 3 + 4)
    }

    @Test func titleTrimsAgainAfterTruncation() {
        let result = title(String(repeating: "ab ", count: 30))
        #expect(result.count == 59)
        #expect(result == String(repeating: "ab ", count: 19) + "ab")
        #expect(!result.hasSuffix(" "))
    }

    // MARK: newNote

    @Test func newNoteNormalizesLineEndingsAndWhitespace() {
        #expect(NoteText.newNote(text: "Hello\r\nWorld\rLast", addDate: false, now: fixedNow, calendar: tokyoCalendar) == "Hello\nWorld\nLast\n")
        #expect(NoteText.newNote(text: "Hello   \n\n\n", addDate: false, now: fixedNow, calendar: tokyoCalendar) == "Hello\n")
        #expect(NoteText.newNote(text: "\n \n\t\nHello\n", addDate: false, now: fixedNow, calendar: tokyoCalendar) == "Hello\n")
        #expect(NoteText.newNote(text: "  indented\nline  with  spaces\n", addDate: false, now: fixedNow, calendar: tokyoCalendar) == "  indented\nline  with  spaces\n")
    }

    @Test func newNoteAddsDateWhenRequestedAndNoOwnFrontMatter() {
        #expect(NoteText.newNote(text: "Hello", addDate: true, now: fixedNow, calendar: tokyoCalendar) == "---\ndate: 2026-12-23\n---\n\nHello\n")
        #expect(NoteText.newNote(text: "Hello", addDate: false, now: fixedNow, calendar: tokyoCalendar) == "Hello\n")
    }

    @Test func newNoteLeavesUserFrontMatterAlone() {
        let withFrontMatter = "---\ntitle: x\n---\n\nBody"
        #expect(NoteText.newNote(text: withFrontMatter, addDate: true, now: fixedNow, calendar: tokyoCalendar) == "---\ntitle: x\n---\n\nBody\n")

        let unclosed = "---\nnot front matter\nBody"
        #expect(NoteText.newNote(text: unclosed, addDate: true, now: fixedNow, calendar: tokyoCalendar) == "---\ndate: 2026-12-23\n---\n\n---\nnot front matter\nBody\n")
    }

    // MARK: appendix

    @Test func appendixSameDayOmitsHeading() {
        let existing = "---\ndate: 2026-12-23\n---\n\nHello\n"
        #expect(appendix(existing, "More") == "\nMore\n")
    }

    @Test func appendixOtherDayAddsHeading() {
        let existing = "---\ndate: 2026-12-22\n---\n\nHello\n"
        #expect(appendix(existing, "More") == "\n### 2026-12-23 내용추가\nMore\n")
    }

    @Test func appendixNoDateAddsHeading() {
        #expect(appendix("Hello\n", "More") == "\n### 2026-12-23 내용추가\nMore\n")
    }

    @Test func appendixQuotedFrontMatterDate() {
        #expect(appendix("---\ndate: \"2026-12-23\"\n---\n\nHello\n", "More") == "\nMore\n")
        #expect(appendix("---\ndate: '2026-12-22'\n---\n\nHello\n", "More") == "\n### 2026-12-23 내용추가\nMore\n")
        #expect(appendix("---\ndate: \"2026-12-23T09:00:00+09:00\"\n---\n\nHello\n", "More") == "\nMore\n")
        #expect(appendix("---\ndate: 2026-12-22 10:00\n---\n\nHello\n", "More") == "\n### 2026-12-23 내용추가\nMore\n")
    }

    @Test func appendixDateHeadingOutsideFences() {
        #expect(appendix("## 2026-12-23 내용추가\nold\n", "More") == "\nMore\n")
        #expect(appendix("### 2026-12-22 old\nold\n## 2026-12-23 newest\n", "More") == "\nMore\n")
        #expect(appendix("# 2026-12-23\n", "More") == "\nMore\n")
        #expect(appendix("## 2026-12-23회의\n", "More") == "\n### 2026-12-23 내용추가\nMore\n")
        #expect(appendix("####### 2026-12-23\n", "More") == "\n### 2026-12-23 내용추가\nMore\n")
        #expect(appendix("#2026-12-23\n", "More") == "\n### 2026-12-23 내용추가\nMore\n")
    }

    @Test func appendixIgnoresDateHeadingsInsideCodeFences() {
        let backtickFence = "---\ndate: 2026-12-22\n---\n\n```markdown\n## 2026-12-23\n```\nHello\n"
        #expect(appendix(backtickFence, "More") == "\n### 2026-12-23 내용추가\nMore\n")

        let tildeFence = "~~~\n## 2026-12-23\n~~~\n## 2026-12-22\n"
        #expect(appendix(tildeFence, "More") == "\n### 2026-12-23 내용추가\nMore\n")

        let earlierRealHeading = "## 2026-12-23\n\n```\n## 2026-12-22\n```\n"
        #expect(appendix(earlierRealHeading, "More") == "\nMore\n")

        let unclosedFence = "```\n## 2026-12-23\n"
        #expect(appendix(unclosedFence, "More") == "\n### 2026-12-23 내용추가\nMore\n")
    }

    @Test func appendixSeparatorRules() {
        #expect(appendix("Hello\n\n", "More") == "### 2026-12-23 내용추가\nMore\n")
        #expect(appendix("Hello\n\n\n", "More") == "### 2026-12-23 내용추가\nMore\n")
        #expect(appendix("Hello\n", "More") == "\n### 2026-12-23 내용추가\nMore\n")
        #expect(appendix("Hello", "More") == "\n\n### 2026-12-23 내용추가\nMore\n")
        #expect(appendix("", "More") == "### 2026-12-23 내용추가\nMore\n")
    }

    @Test func appendixEmptySuffixOmitsSpace() {
        #expect(appendix("Hello\n", "More", suffix: "") == "\n### 2026-12-23\nMore\n")
    }

    @Test func appendixCRLFFile() {
        #expect(appendix("Hello\r\n", "More") == "\r\n### 2026-12-23 내용추가\r\nMore\r\n")
        #expect(appendix("Hello\r\n\r\n", "More") == "### 2026-12-23 내용추가\r\nMore\r\n")
        #expect(appendix("Hello\r\nWorld", "More") == "\r\n\r\n### 2026-12-23 내용추가\r\nMore\r\n")
        #expect(appendix("---\r\ndate: 2026-12-23\r\n---\r\n\r\nHello\r\n", "More") == "\r\nMore\r\n")
        #expect(appendix("Hello\r\n", "line1\r\nline2") == "\r\n### 2026-12-23 내용추가\r\nline1\r\nline2\r\n")
    }

    @Test func appendixNormalizesBody() {
        let existing = "Hello\n"
        #expect(appendix(existing, "\n\n  More  \r\nline2  \n\n\n") == "\n### 2026-12-23 내용추가\n  More  \nline2\n")
        #expect(appendix(existing, "   \n\t") == "\n### 2026-12-23 내용추가\n\n")
    }
}
