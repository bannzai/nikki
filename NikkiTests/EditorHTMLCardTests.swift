import Foundation
import Testing

@testable import Nikki

#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif

/// img・details の行に重ねるカードの列挙と、開閉の書き換えを検証する。
struct EditorHTMLCardTests {
    @Test("カーソルの無い img・details の行だけを列挙する")
    func cardsSkipCaretLineAndOtherLines() {
        let text = "朝\n<img alt=\"夕焼け\">\n- [ ] 麦茶\n<details open><summary>メモ</summary></details>" as NSString
        #expect(
            editorHTMLCards(text: text, selectedRange: NSRange(location: 0, length: 0)).map(\.lineText)
                == ["<img alt=\"夕焼け\">", "<details open><summary>メモ</summary></details>"]
        )
        #expect(
            editorHTMLCards(text: text, selectedRange: NSRange(location: 4, length: 0)).map(\.lineText)
                == ["<details open><summary>メモ</summary></details>"]
        )
        #expect(editorHTMLCards(text: "", selectedRange: NSRange(location: 0, length: 0)).isEmpty)
    }

    @Test("行の範囲は、どの改行の文字も含まない", arguments: ["\n", "\r\n", "\u{2029}"])
    func cardRangeExcludesNewline(newline: String) {
        #expect(
            editorHTMLCards(text: "<img alt=\"a\">\(newline)朝" as NSString, selectedRange: NSRange(location: 15, length: 0)).first?.lineRange
                == NSRange(location: 0, length: 13)
        )
    }

    @Test("U+2028 で区切られた行は、カードにせず HTML のまま見せる")
    func lineSeparatedHTMLStaysSource() throws {
        let text = "朝\u{2028}<img alt=\"a\">\n<img alt=\"b\">\n夜"
        #expect(
            editorHTMLCards(text: text as NSString, selectedRange: NSRange(location: 0, length: 0)).map(\.lineText)
                == ["<img alt=\"b\">"]
        )
        let textStorage = NSTextStorage(string: text)
        editorRestyle(
            textStorage: textStorage,
            range: NSRange(location: 0, length: textStorage.length),
            bodyFontSize: 15,
            selectedRange: NSRange(location: 0, length: 0),
            markedRange: nil
        )
        #expect(textStorage.attribute(.foregroundColor, at: 2, effectiveRange: nil) as? EditorTextColor != .clear)
        #expect(textStorage.attribute(.foregroundColor, at: 16, effectiveRange: nil) as? EditorTextColor == .clear)
    }

    @Test(
        "開閉は open 属性の付け外しになり、行より後ろのキャレットだけがずれる",
        arguments: [
            ("<details><summary>メモ</summary></details>", "<details open><summary>メモ</summary></details>", 5),
            ("<details open><summary>メモ</summary></details>", "<details><summary>メモ</summary></details>", -5),
        ]
    )
    func detailsToggleEdit(lineText: String, expectedText: String, caretShift: Int) {
        let length = (lineText as NSString).length
        let card = EditorHTMLCard(lineRange: NSRange(location: 2, length: length), lineText: lineText)
        #expect(
            editorDetailsToggleEdit(card: card, selectedRange: NSRange(location: length + 3, length: 1))
                == EditorTextEdit(
                    range: card.lineRange,
                    replacement: expectedText,
                    selectedRange: NSRange(location: length + 3 + caretShift, length: 1)
                )
        )
        #expect(
            editorDetailsToggleEdit(card: card, selectedRange: NSRange(location: 1, length: 0))?.selectedRange
                == NSRange(location: 1, length: 0)
        )
    }

    @Test("垂直タブ・改ページの混ざる行は、後ろの文字が隠れないようカードにしない", arguments: ["\u{B}", "\u{C}"])
    func lineWithVerticalTabIsNotCard(character: String) {
        #expect(
            editorHTMLCards(
                text: "<img alt=\"a\">\(character)朝\n夜" as NSString,
                selectedRange: NSRange(location: 17, length: 0)
            ).isEmpty
        )
    }

    @Test(
        "書き換えても開閉が裏返らない details の行は、押しても本文を変えない",
        arguments: [
            "<details class=\"a\"",
            "<details class=\"a><summary>メモ</summary></details>",
            "<details title=\"a>b",
            "<details/>",
        ]
    )
    func malformedDetailsIsNotToggled(lineText: String) {
        #expect(
            editorDetailsToggleEdit(
                card: EditorHTMLCard(
                    lineRange: NSRange(location: 0, length: (lineText as NSString).length),
                    lineText: lineText
                ),
                selectedRange: NSRange(location: 0, length: 0)
            ) == nil
        )
    }

    @Test("img の行は開閉しない")
    func imageIsNotToggled() {
        #expect(
            editorDetailsToggleEdit(
                card: EditorHTMLCard(lineRange: NSRange(location: 0, length: 13), lineText: "<img alt=\"a\">"),
                selectedRange: NSRange(location: 0, length: 0)
            ) == nil
        )
    }
}
