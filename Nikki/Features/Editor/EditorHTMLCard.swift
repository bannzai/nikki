import SwiftUI

/// img・details の行のうち、HTML のまま見せる行 (editorHTMLLineRevealsSource) を除いた行に重ねて表示するカード。
struct EditorHTMLCard: Equatable {
    /// カードを重ねる行のドキュメント内の範囲 (改行は含まない)。
    var lineRange: NSRange
    /// 行の文字。表示の内容と、開閉の書き換えの元になる。
    var lineText: String
}

/// カードを重ねる行を本文全体から、出現順に列挙する。img・details の行のうち、
/// editorHTMLLineRevealsSource が HTML のまま見せるとした行は含めない。
func editorHTMLCards(text: NSString, selectedRange: NSRange) -> [EditorHTMLCard] {
    var cards: [EditorHTMLCard] = []
    var location = 0
    while location < text.length {
        let lineRange = text.lineRange(for: NSRange(location: location, length: 0))
        location = NSMaxRange(lineRange)
        let contentRange = editorLineContentRange(lineRange: lineRange, text: text)
        let lineText = text.substring(with: contentRange)
        if editorLineStyle(lineText: lineText) == .html,
            !editorHTMLLineRevealsSource(lineRange: lineRange, selectedRange: selectedRange, text: text)
        {
            cards.append(EditorHTMLCard(lineRange: contentRange, lineText: lineText))
        }
    }
    return cards
}

/// img・details の行を、カードにせず HTML のまま見せるか。カーソルのある行のほか、段落の一部だけの行 (U+2028 で
/// 区切られた行) と、垂直タブ・改ページの混ざる行も含む。行の高さは段落ごとにしか持たせられず、カードの場所を
/// 空けられないため。また、パーサは垂直タブ・改ページでもブロックを分け、後ろの文字がカードに隠れるため。
/// 同じ理由で、タグと要約の外に文字のある行 (画像の後ろに文を続けた行や、details の中に本文を書いた行) と、
/// 開始タグの閉じていない行も含む。
/// - Parameter lineRange: 行末の改行を含む行の範囲。
func editorHTMLLineRevealsSource(lineRange: NSRange, selectedRange: NSRange, text: NSString) -> Bool {
    editorLineRevealsSyntax(lineRange: lineRange, selectedRange: selectedRange, text: text)
        || !NSEqualRanges(text.paragraphRange(for: lineRange), lineRange)
        || text.rangeOfCharacter(
            from: .newlines,
            range: editorLineContentRange(lineRange: lineRange, text: text)
        ).location != NSNotFound
        || Block.hasTextOutsideTag(
            htmlLine: text.substring(with: editorLineContentRange(lineRange: lineRange, text: text))
        )
}

/// カードの上下に空ける余白。iPhone SE と macOS の画面で、前後の行と詰まらずに見えることを確かめた値。
let editorHTMLCardVerticalSpacing: CGFloat = 6

/// カードの高さ。img は EditorImageBlock の高さ、details は要約を1行で見せる EditorDetailsBlock が収まる高さ。
func editorHTMLCardHeight(lineText: String) -> CGFloat {
    if case .image = Block.blocks(fromMarkdown: lineText).first {
        return EditorImageBlock.height
    }
    return 48
}

/// カードを重ねる行の高さ。カードの高さに上下の余白を足した値で、この高さを行に持たせてカードの場所を空ける。
func editorHTMLCardLineHeight(lineText: String) -> CGFloat {
    editorHTMLCardHeight(lineText: lineText) + editorHTMLCardVerticalSpacing * 2
}

/// details の行の開閉を裏返す置き換え。行より後ろにあるキャレット・選択は、変わった文字数だけずらす。
/// details でない行と、書き換えても開閉が裏返ったと読まれない行 (開始タグや引用符が閉じていない行など) では nil を返す。
/// 書き換えると、押すたびに open が本文に増えていくため。
func editorDetailsToggleEdit(card: EditorHTMLCard, selectedRange: NSRange) -> EditorTextEdit? {
    guard case .details(_, _, let isCollapsed, _) = Block.blocks(fromMarkdown: card.lineText).first,
        case let replacement = Block.togglingDetailsOpenAttribute(rawMarkdown: card.lineText, opens: isCollapsed),
        case .details(_, _, !isCollapsed, _) = Block.blocks(fromMarkdown: replacement).first
    else {
        return nil
    }
    return EditorTextEdit(
        range: card.lineRange,
        replacement: replacement,
        selectedRange: NSRange(
            location: selectedRange.location >= NSMaxRange(card.lineRange)
                ? selectedRange.location + (replacement as NSString).length - card.lineRange.length
                : selectedRange.location,
            length: selectedRange.length
        )
    )
}

/// location の文字を含む行が、本文の配置の中で占める矩形。location が本文の外の時と、画面から離れていて
/// 行の配置がまだ確定していない (矩形が概算の) 時は nil を返す。
func editorLineFrame(textLayoutManager: NSTextLayoutManager, location: Int) -> CGRect? {
    textLayoutManager.location(textLayoutManager.documentRange.location, offsetBy: location)
        .flatMap { textLayoutManager.textLayoutFragment(for: $0) }
        .flatMap { $0.state == .layoutAvailable ? $0.layoutFragmentFrame : nil }
}

/// img・details の行に重ねるカードの表示。img はタップで、details はメニューから HTML の編集に移る。
struct EditorHTMLCardView: View {
    /// 行の文字。
    let lineText: String
    /// カードの地に使う紙の色。UIKit・AppKit を挟むと環境の値が届かないため、値で受け取る。
    let paperColor: Color
    /// details の開閉を切り替える時に呼ばれる。
    let onToggle: () -> Void
    /// 行の HTML を編集する時に呼ばれる。
    let onEdit: () -> Void

    var body: some View {
        Group {
            switch Block.blocks(fromMarkdown: lineText).first {
            case .image(_, let label, _):
                Button(action: onEdit) {
                    EditorImageBlock(label: label)
                }
            case .details(_, let summary, let isCollapsed, _):
                Button(action: onToggle) {
                    EditorDetailsBlock(summary: summary, isCollapsed: isCollapsed)
                        .lineLimit(1)
                        .contentShape(Rectangle())
                }
                .accessibilityValue(isCollapsed ? Text("Collapsed") : Text("Expanded"))
            default:
                EmptyView()
            }
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button(action: onEdit) {
                Text("Edit HTML")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .environment(\.paperColor, paperColor)
        // 本文の文字とカードの高さは端末の文字の大きさの設定で変わらないため、カードの文字も標準の大きさに固定する。
        .dynamicTypeSize(.large)
    }
}

/// img と、開いた details のカードのプレビュー。
struct EditorHTMLCardView_Previews: PreviewProvider {
    static var previews: some View {
        VStack {
            EditorHTMLCardView(lineText: "<img alt=\"夕焼けの写真\">", paperColor: .inkPaper, onToggle: {}, onEdit: {})
                .frame(height: editorHTMLCardHeight(lineText: "<img>"))
            EditorHTMLCardView(
                lineText: "<details open><summary>病院メモ</summary></details>",
                paperColor: .inkPaper,
                onToggle: {},
                onEdit: {}
            )
            .frame(height: editorHTMLCardHeight(lineText: "<details>"))
        }
        .padding()
        .background(Color.inkPaper)
    }
}
