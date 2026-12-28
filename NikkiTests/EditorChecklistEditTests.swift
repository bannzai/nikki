import Foundation
import Testing

@testable import Nikki

/// 入力支援 (Return・ショートカット) の置き換えを検証する。
struct EditorChecklistEditTests {
    /// edit を text に適用した本文。
    private func applied(edit: EditorTextEdit?, text: String) -> String? {
        edit.map { (text as NSString).replacingCharacters(in: $0.range, with: $0.replacement) }
    }

    // MARK: - editorReturnEdit

    @Test("本文のある項目の Return は、完了・未完了によらず次の行に未完了の項目を続ける", arguments: ["- [ ] 麦茶", "- [x] 麦茶", "- [X] 麦茶"])
    func returnContinuesChecklist(line: String) {
        let edit = editorReturnEdit(text: (line + "\n朝") as NSString, selectedRange: NSRange(location: 8, length: 0))
        #expect(applied(edit: edit, text: line + "\n朝") == line + "\n- [ ] \n朝")
        #expect(edit?.selectedRange == NSRange(location: 15, length: 0))
    }

    @Test("項目の途中の Return は、後ろの文字を次の項目に移す")
    func returnSplitsChecklistItem() {
        let edit = editorReturnEdit(text: "- [ ] 麦茶", selectedRange: NSRange(location: 7, length: 0))
        #expect(applied(edit: edit, text: "- [ ] 麦茶") == "- [ ] 麦\n- [ ] 茶")
        #expect(edit?.selectedRange == NSRange(location: 14, length: 0))
    }

    @Test("文字を選択した Return は、選択を消して次の項目を続ける")
    func returnReplacesSelection() {
        #expect(
            applied(edit: editorReturnEdit(text: "- [ ] 麦茶と水", selectedRange: NSRange(location: 7, length: 2)), text: "- [ ] 麦茶と水") == "- [ ] 麦\n- [ ] 水"
        )
    }

    @Test("空の項目と空白だけの項目の Return は、記法を消してリストを終える", arguments: ["- [ ] ", "- [x] ", "- [ ]   ", "- [ ] \u{3000}"])
    func returnOnEmptyItemEndsChecklist(line: String) {
        let edit = editorReturnEdit(text: ("朝\n" + line + "\n昼") as NSString, selectedRange: NSRange(location: 8, length: 0))
        #expect(applied(edit: edit, text: "朝\n" + line + "\n昼") == "朝\n\n昼")
        #expect(edit?.selectedRange == NSRange(location: 2, length: 0))
    }

    @Test("空の項目から次の行まで選択した Return は、選択を消して次の項目を続ける")
    func returnReplacesSelectionStartingInEmptyItem() {
        #expect(
            applied(
                edit: editorReturnEdit(text: "- [ ] \n朝昼", selectedRange: NSRange(location: 6, length: 2)),
                text: "- [ ] \n朝昼"
            ) == "- [ ] \n- [ ] 昼"
        )
    }

    @Test("次の項目の行頭か記法の途中まで選択した Return は、普通の改行に任せて記法を二重にしない", arguments: ["- [ ] b", "- [x] b"])
    func returnWithSelectionEndingBeforeNextSyntaxIsNotHandled(nextLine: String) {
        let text = ("- [ ] a\n" + nextLine) as NSString
        #expect(editorReturnEdit(text: text, selectedRange: NSRange(location: 6, length: 2)) == nil)
        #expect(editorReturnEdit(text: text, selectedRange: NSRange(location: 6, length: 7)) == nil)
        // 次の項目の記法まで全部選んだ時は、記法ごと置き換わるため続ける。
        #expect(
            applied(
                edit: editorReturnEdit(text: text, selectedRange: NSRange(location: 7, length: 7)),
                text: text as String
            ) == "- [ ] a\n- [ ] b"
        )
    }

    @Test(
        "後ろの行の行頭まで選択した Return は、普通の改行に任せて後ろの行を変えない",
        arguments: ["<img alt=\"夕焼け\">", "<details><summary>メモ</summary></details>", "# 見出し", "- 朝", "朝"]
    )
    func returnWithSelectionEndingAtNextLineHeadIsNotHandled(nextLine: String) {
        #expect(
            editorReturnEdit(text: "- [ ] a\n\(nextLine)" as NSString, selectedRange: NSRange(location: 6, length: 2)) == nil
        )
    }

    @Test("絵文字のように 2 単位で数える文字があっても、キャレットが正しい位置に入る")
    func returnAndToggleCountUTF16() {
        #expect(
            editorReturnEdit(text: "- [ ] 🍵", selectedRange: NSRange(location: 8, length: 0))?.selectedRange
                == NSRange(location: 15, length: 0)
        )
        #expect(
            editorChecklistToggleEdit(text: "🍵朝", selectedRange: NSRange(location: 2, length: 0))?.selectedRange
                == NSRange(location: 8, length: 0)
        )
    }

    @Test("チェックリスト行でない時と、キャレットが記法の中にある時は、普通の改行に任せる")
    func returnOutsideChecklistIsNotHandled() {
        #expect(editorReturnEdit(text: "", selectedRange: NSRange(location: 0, length: 0)) == nil)
        #expect(editorReturnEdit(text: "朝", selectedRange: NSRange(location: 1, length: 0)) == nil)
        #expect(editorReturnEdit(text: "# 朝", selectedRange: NSRange(location: 3, length: 0)) == nil)
        #expect(editorReturnEdit(text: "- [ ] 麦茶", selectedRange: NSRange(location: 0, length: 0)) == nil)
        #expect(editorReturnEdit(text: "- [ ] 麦茶", selectedRange: NSRange(location: 5, length: 0)) == nil)
        // 末尾の改行の後ろは、チェックリストの次の空の行。
        #expect(editorReturnEdit(text: "- [ ] 麦茶\n", selectedRange: NSRange(location: 9, length: 0)) == nil)
    }

    // MARK: - editorChecklistToggleEdit

    @Test(
        "1行の切り替え",
        arguments: [
            // 平文・見出し・空行はチェックボックスを付ける。
            ("朝", 1, "- [ ] 朝", 7),
            ("", 0, "- [ ] ", 6),
            ("# 朝", 0, "- [ ] # 朝", 6),
            // 箇条書きは「- 」を記法の一部として使う。
            ("- 朝", 3, "- [ ] 朝", 7),
            ("- 朝", 0, "- [ ] 朝", 0),
            // チェックリスト行は完了を裏返し、キャレットは動かさない。
            ("- [ ] 朝", 7, "- [x] 朝", 7),
            ("- [x] 朝", 0, "- [ ] 朝", 0),
            ("- [X] 朝", 7, "- [ ] 朝", 7),
        ]
    )
    func toggleSingleLine(text: String, caretLocation: Int, expectedText: String, expectedCaretLocation: Int) {
        let edit = editorChecklistToggleEdit(text: text as NSString, selectedRange: NSRange(location: caretLocation, length: 0))
        #expect(applied(edit: edit, text: text) == expectedText)
        #expect(edit?.selectedRange == NSRange(location: expectedCaretLocation, length: 0))
    }

    @Test("キャレットの行だけを変え、前後の行は変えない")
    func toggleKeepsOtherLines() {
        #expect(
            applied(edit: editorChecklistToggleEdit(text: "朝\n昼\n夜", selectedRange: NSRange(location: 2, length: 0)), text: "朝\n昼\n夜") == "朝\n- [ ] 昼\n夜"
        )
    }

    @Test(
        "複数行の切り替え",
        arguments: [
            // 平文が混ざる時は平文だけに付け、空行と既にある項目は変えない。
            ("朝\n\n- [x] 昼", "- [ ] 朝\n\n- [x] 昼"),
            // 未完了が残る時は全部を完了にする。
            ("- [ ] 朝\n- [x] 昼", "- [x] 朝\n- [x] 昼"),
            // 全部が完了なら未完了に戻す。
            ("- [x] 朝\n\n- [x] 昼", "- [ ] 朝\n\n- [ ] 昼"),
        ]
    )
    func toggleMultipleLines(text: String, expectedText: String) {
        #expect(
            applied(
                edit: editorChecklistToggleEdit(
                    text: text as NSString,
                    selectedRange: NSRange(location: 0, length: (text as NSString).length)
                ),
                text: text
            ) == expectedText
        )
    }

    @Test("後ろの空の行の行頭まで選択した Return は、項目を続ける")
    func returnWithSelectionEndingAtEmptyLineContinues() {
        #expect(
            applied(
                edit: editorReturnEdit(text: "- [ ] a\n\nb", selectedRange: NSRange(location: 6, length: 2)),
                text: "- [ ] a\n\nb"
            ) == "- [ ] \n- [ ] \nb"
        )
    }

    @Test("垂直タブと改ページは改行に数えず、1 つの行として切り替わる", arguments: ["\u{B}", "\u{C}"])
    func toggleTreatsVerticalTabAsSameLine(character: String) {
        #expect(
            editorChecklistToggleEdit(text: "- [ ] 朝\(character)昼" as NSString, selectedRange: NSRange(location: 7, length: 0))?
                .replacement == "- [x] 朝\(character)昼"
        )
    }

    @Test("CRLF で区切られた行の間に、余分なチェックボックスを入れない")
    func toggleKeepsCarriageReturnLineFeed() {
        #expect(
            editorChecklistToggleEdit(text: "朝\r\n昼", selectedRange: NSRange(location: 0, length: 4))?.replacement
                == "- [ ] 朝\r\n- [ ] 昼"
        )
    }

    @Test("LF 以外の改行で区切られた行も、改行の文字を残してすべて切り替わる")
    func toggleKeepsLineSeparator() {
        let edit = editorChecklistToggleEdit(text: "- [ ] 朝\u{2028}- [ ] 昼", selectedRange: NSRange(location: 0, length: 15))
        #expect(edit?.replacement == "- [x] 朝\u{2028}- [x] 昼")
        #expect(edit?.selectedRange == NSRange(location: 0, length: 15))
    }

    @Test("複数行に付けると、選択の両端が付けた文字の分だけずれる")
    func toggleMovesSelection() {
        let edit = editorChecklistToggleEdit(text: "朝昼\n夜", selectedRange: NSRange(location: 1, length: 3))
        #expect(applied(edit: edit, text: "朝昼\n夜") == "- [ ] 朝昼\n- [ ] 夜")
        #expect(edit?.selectedRange == NSRange(location: 7, length: 9))
    }

    @Test("img・details の行だけの時と、空行だけを複数選んだ時は何もしない")
    func toggleWithoutTargetDoesNothing() {
        #expect(editorChecklistToggleEdit(text: "<img alt=\"夕焼け\">", selectedRange: NSRange(location: 3, length: 0)) == nil)
        #expect(editorChecklistToggleEdit(text: "\n\n朝", selectedRange: NSRange(location: 0, length: 2)) == nil)
    }

    // MARK: - editorChecklistSyntaxKern

    @Test("行の装飾を付けると、完了・未完了・大文字の記法の幅がそろう", arguments: [13, 15, 17] as [CGFloat], [true, false])
    func syntaxWidthsMatch(bodyFontSize: CGFloat, revealsSyntax: Bool) throws {
        let widths = try ["- [ ] 朝", "- [x] 朝", "- [X] 朝"].map { lineText in
            let attributes = editorLineAttributes(
                lineText: lineText,
                lineRange: NSRange(location: 0, length: 7),
                bodyFontSize: bodyFontSize,
                revealsSyntax: revealsSyntax
            )
            let line = NSMutableAttributedString(string: lineText, attributes: attributes.lineAttributes)
            line.addAttributes(try #require(attributes.syntaxAttributes), range: try #require(attributes.syntaxRange))
            return line.attributedSubstring(from: NSRange(location: 0, length: 6)).size().width
        }
        // 半ポイント未満の差は、画面の画素の幅に届かず見えない。
        #expect(abs(widths[0] - widths[1]) < 0.5)
        #expect(abs(widths[0] - widths[2]) < 0.5)
    }
}
