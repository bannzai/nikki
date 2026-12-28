import SwiftUI

/// 本文の1か所の置き換えと、その後の選択範囲。入力支援 (Return・ショートカット) と details の開閉の結果を表し、
/// EditorTextView が取り消しに乗る経路でテキストビューへ適用する。
struct EditorTextEdit: Equatable {
    /// 置き換える範囲。
    var range: NSRange
    /// 置き換え後の文字。
    var replacement: String
    /// 置き換えた後の選択範囲 (キャレット)。
    var selectedRange: NSRange
}

/// チェックリスト行で Return を押した時の置き換え。本文のある項目では次の行に未完了の項目を続け、
/// 空の項目 (空白だけの項目を含む) では記法を消してリストを終える (Obsidian と同じ)。チェックリスト行でない時と、
/// キャレットが記法の中か前にある時、選択が空でない後ろの行の行頭か、後ろの項目の記法の途中で終わる時は nil を返し、普通の改行に任せる。
/// - Parameter selectedRange: 改行で置き換わる範囲 (キャレットだけなら長さ 0)。
func editorReturnEdit(text: NSString, selectedRange: NSRange) -> EditorTextEdit? {
    let contentRange = editorLineContentRange(
        lineRange: text.lineRange(for: NSRange(location: selectedRange.location, length: 0)),
        text: text
    )
    guard case .checklistItem(_, let syntaxRange) = editorLineStyle(lineText: text.substring(with: contentRange)),
        selectedRange.location >= contentRange.location + syntaxRange.length
    else {
        return nil
    }
    let endLineRange = editorLineContentRange(
        lineRange: text.lineRange(for: NSRange(location: NSMaxRange(selectedRange), length: 0)),
        text: text
    )
    // 後ろの行が丸ごと残る時に記法を足すと、見出し・画像などの行までチェックリストの項目に変わるため。
    if endLineRange.location > contentRange.location, endLineRange.length > 0,
        NSMaxRange(selectedRange) == endLineRange.location
    {
        return nil
    }
    // 後ろの項目の記法の途中で終わる時は、残った記法と二重になるため。
    if endLineRange.location > contentRange.location,
        case .checklistItem(_, let endSyntaxRange) = editorLineStyle(lineText: text.substring(with: endLineRange)),
        NSMaxRange(selectedRange) < endLineRange.location + endSyntaxRange.length
    {
        return nil
    }
    if selectedRange.length == 0,
        text.substring(with: contentRange).dropFirst(Block.uncheckedPrefix.count).allSatisfy(\.isWhitespace)
    {
        return EditorTextEdit(
            range: contentRange,
            replacement: "",
            selectedRange: NSRange(location: contentRange.location, length: 0)
        )
    }
    let replacement = "\n" + Block.uncheckedPrefix
    return EditorTextEdit(
        range: selectedRange,
        replacement: replacement,
        selectedRange: NSRange(location: selectedRange.location + (replacement as NSString).length, length: 0)
    )
}

/// 選択している行のチェックボックスを切り替える置き換え。チェックボックスの無い行があれば、その行に
/// 未完了のチェックボックスを付ける。すべてチェックリスト行なら、未完了が残る時は全部を完了に、
/// 全部が完了なら未完了に戻す。複数行を選んだ時の空行と、img・details の行は変えない。
/// 変える行が無い時は nil を返す。
func editorChecklistToggleEdit(text: NSString, selectedRange: NSRange) -> EditorTextEdit? {
    let selectedLineRange = text.lineRange(for: selectedRange)
    let targetRange = editorLineContentRange(lineRange: selectedLineRange, text: text)
    var lineRanges: [NSRange] = []
    var location = selectedLineRange.location
    repeat {
        let lineRange = text.lineRange(for: NSRange(location: location, length: 0))
        lineRanges.append(lineRange)
        location = NSMaxRange(lineRange)
    } while location < NSMaxRange(selectedLineRange)
    let contentRanges = lineRanges.map { editorLineContentRange(lineRange: $0, text: text) }
    let lineTexts = contentRanges.map { text.substring(with: $0) }
    let lineStyles = lineTexts.map { editorLineStyle(lineText: $0) }

    /// index の行が、チェックボックスを付ける対象か。
    func addsCheckbox(index: Int) -> Bool {
        switch lineStyles[index] {
        case .paragraph, .heading:
            return lineTexts.count == 1 || !lineTexts[index].trimmingCharacters(in: .whitespaces).isEmpty
        case .checklistItem, .html:
            return false
        }
    }

    let addsAnyCheckbox = lineTexts.indices.contains { addsCheckbox(index: $0) }
    let completes = lineStyles.contains { style in
        if case .checklistItem(let done, _) = style {
            return !done
        }
        return false
    }

    var replacement = ""
    var newSelectionStart = selectedRange.location
    var newSelectionEnd = NSMaxRange(selectedRange)
    for (index, lineText) in lineTexts.enumerated() {
        if addsCheckbox(index: index) {
            // 「- 」で始まる箇条書きは、行頭の「- 」をチェックボックスの記法の一部として使う。
            let keptPrefix = lineText.hasPrefix("- ") ? "- " : ""
            let inserted = String(Block.uncheckedPrefix.dropFirst(keptPrefix.count))
            replacement += keptPrefix + inserted + lineText.dropFirst(keptPrefix.count)
            // 文字を足した位置より後ろにあるキャレット・選択の端は、足した文字の分だけ後ろへずらす。
            let insertedLocation = contentRanges[index].location + keptPrefix.utf16.count
            if selectedRange.location >= insertedLocation {
                newSelectionStart += inserted.utf16.count
            }
            if NSMaxRange(selectedRange) >= insertedLocation {
                newSelectionEnd += inserted.utf16.count
            }
        } else if case .checklistItem = lineStyles[index], !addsAnyCheckbox {
            replacement +=
                (completes ? Block.checkedPrefix : Block.uncheckedPrefix) + lineText.dropFirst(Block.uncheckedPrefix.count)
        } else {
            replacement += lineText
        }
        // LF 以外の改行 (U+2028 等) も、元の文字のまま残す。
        if index < lineTexts.count - 1 {
            replacement += text.substring(
                with: NSRange(
                    location: NSMaxRange(contentRanges[index]),
                    length: lineRanges[index].length - contentRanges[index].length
                )
            )
        }
    }

    if replacement == text.substring(with: targetRange) {
        return nil
    }
    return EditorTextEdit(
        range: targetRange,
        replacement: replacement,
        selectedRange: NSRange(location: newSelectionStart, length: newSelectionEnd - newSelectionStart)
    )
}
