import SwiftUI

/// 本文の1か所の置き換えと、その後の選択範囲。入力支援 (Return・ショートカット) の結果を表し、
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
/// 空の項目では記法を消してリストを終える (Obsidian と同じ)。チェックリスト行でない時と、
/// キャレットが記法の中か前にある時、
/// 選択が後ろの項目の記法より前か、img・details の行の行頭で終わる時は nil を返し、普通の改行に任せる。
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
    // 選択が後ろの項目の行頭か記法の途中で終わる時は、その項目の記法が残るため、記法を足すと二重になる。
    let endLineRange = editorLineContentRange(
        lineRange: text.lineRange(for: NSRange(location: NSMaxRange(selectedRange), length: 0)),
        text: text
    )
    if endLineRange.location > contentRange.location,
        case .checklistItem(_, let endSyntaxRange) = editorLineStyle(lineText: text.substring(with: endLineRange)),
        NSMaxRange(selectedRange) < endLineRange.location + endSyntaxRange.length
    {
        return nil
    }
    if selectedRange.length == 0, contentRange.length == syntaxRange.length {
        return EditorTextEdit(
            range: contentRange,
            replacement: "",
            selectedRange: NSRange(location: contentRange.location, length: 0)
        )
    }
    // 記法を足すと img・details の行がチェックリストの項目として読まれ、カードが出なくなるため。
    if endLineRange.location > contentRange.location, NSMaxRange(selectedRange) == endLineRange.location,
        case .html = editorLineStyle(lineText: text.substring(with: endLineRange))
    {
        return nil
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
    let targetRange = editorLineContentRange(lineRange: text.lineRange(for: selectedRange), text: text)
    let lineTexts = text.substring(with: targetRange).components(separatedBy: "\n")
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

    var newLineTexts: [String] = []
    var newSelectionStart = selectedRange.location
    var newSelectionEnd = NSMaxRange(selectedRange)
    var lineLocation = targetRange.location
    for (index, lineText) in lineTexts.enumerated() {
        if addsCheckbox(index: index) {
            // 「- 」で始まる箇条書きは、行頭の「- 」をチェックボックスの記法の一部として使う。
            let keptPrefix = lineText.hasPrefix("- ") ? "- " : ""
            let inserted = String(Block.uncheckedPrefix.dropFirst(keptPrefix.count))
            newLineTexts.append(keptPrefix + inserted + lineText.dropFirst(keptPrefix.count))
            // 文字を足した位置より後ろにあるキャレット・選択の端は、足した文字の分だけ後ろへずらす。
            let insertedLocation = lineLocation + keptPrefix.utf16.count
            if selectedRange.location >= insertedLocation {
                newSelectionStart += inserted.utf16.count
            }
            if NSMaxRange(selectedRange) >= insertedLocation {
                newSelectionEnd += inserted.utf16.count
            }
        } else if case .checklistItem = lineStyles[index], !addsAnyCheckbox {
            newLineTexts.append(
                (completes ? Block.checkedPrefix : Block.uncheckedPrefix) + lineText.dropFirst(Block.uncheckedPrefix.count)
            )
        } else {
            newLineTexts.append(lineText)
        }
        lineLocation += lineText.utf16.count + 1
    }

    if newLineTexts == lineTexts {
        return nil
    }
    return EditorTextEdit(
        range: targetRange,
        replacement: newLineTexts.joined(separator: "\n"),
        selectedRange: NSRange(location: newSelectionStart, length: newSelectionEnd - newSelectionStart)
    )
}
