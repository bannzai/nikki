import Foundation
import Testing

@testable import Nikki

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

    @Test("行の範囲は、どの改行の文字も含まない", arguments: ["\n", "\r\n", "\u{2028}", "\u{2029}"])
    func cardRangeExcludesNewline(newline: String) {
        #expect(
            editorHTMLCards(text: "<img alt=\"a\">\(newline)朝" as NSString, selectedRange: NSRange(location: 15, length: 0)).first?.lineRange
                == NSRange(location: 0, length: 13)
        )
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
