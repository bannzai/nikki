import SwiftUI

/// カーソルの無い img・details の行に重ねて表示するカード。
struct EditorHTMLCard: Equatable {
    /// カードを重ねる行のドキュメント内の範囲 (改行は含まない)。
    var lineRange: NSRange
    /// 行の文字。表示の内容と、開閉の書き換えの元になる。
    var lineText: String
}

/// カードを重ねる行 (カーソルの無い img・details の行) を本文全体から列挙する。
/// カーソルのある行は HTML を生で見せて編集できるようにするため重ねない。
func editorHTMLCards(text: NSString, selectedRange: NSRange) -> [EditorHTMLCard] {
    var cards: [EditorHTMLCard] = []
    var location = 0
    while location < text.length {
        let lineRange = text.lineRange(for: NSRange(location: location, length: 0))
        location = NSMaxRange(lineRange)
        let contentRange = editorLineContentRange(lineRange: lineRange, text: text)
        let lineText = text.substring(with: contentRange)
        if editorLineStyle(lineText: lineText) == .html,
            !editorLineRevealsSyntax(lineRange: lineRange, selectedRange: selectedRange, text: text)
        {
            cards.append(EditorHTMLCard(lineRange: contentRange, lineText: lineText))
        }
    }
    return cards
}

/// カードの上下に空ける余白。前後の行と詰まって見えないようにする。
let editorHTMLCardVerticalSpacing: CGFloat = 6

/// カードの高さ。img は EditorImageBlock の高さ、details は要約を1行で見せる EditorDetailsBlock が収まる高さ。
func editorHTMLCardHeight(lineText: String) -> CGFloat {
    if case .image = Block.blocks(fromMarkdown: lineText).first {
        return 150
    }
    return 48
}

/// カードを重ねる行の高さ。カードの高さに上下の余白を足した値で、この高さを行に持たせてカードの場所を空ける。
func editorHTMLCardLineHeight(lineText: String) -> CGFloat {
    editorHTMLCardHeight(lineText: lineText) + editorHTMLCardVerticalSpacing * 2
}

/// details の行の開閉を裏返す置き換え。行より後ろにあるキャレット・選択は、変わった文字数だけずらす。
/// details でない行では nil を返す。
func editorDetailsToggleEdit(card: EditorHTMLCard, selectedRange: NSRange) -> EditorTextEdit? {
    guard case .details(_, _, let isCollapsed, _) = Block.blocks(fromMarkdown: card.lineText).first else {
        return nil
    }
    let replacement = Block.togglingDetailsOpenAttribute(rawMarkdown: card.lineText, opens: isCollapsed)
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

/// location の文字を含む行が、本文の配置の中で占める矩形。location が本文の外の時は nil を返す。
/// 画面外の行の矩形は、配置を確定させていなければ概算になる。
func editorLineFrame(textLayoutManager: NSTextLayoutManager, location: Int) -> CGRect? {
    textLayoutManager.location(textLayoutManager.documentRange.location, offsetBy: location)
        .flatMap { textLayoutManager.textLayoutFragment(for: $0) }?
        .layoutFragmentFrame
}

/// 画面の近くにあり、配置が確定している本文の範囲。まだ画面に配置していない時は、どの行も画面外と
/// 決められないため、本文全体を返す。
func editorViewportRange(textLayoutManager: NSTextLayoutManager) -> NSRange {
    let documentRange = textLayoutManager.documentRange
    let viewportRange = textLayoutManager.textViewportLayoutController.viewportRange ?? documentRange
    return NSRange(
        location: textLayoutManager.offset(from: documentRange.location, to: viewportRange.location),
        length: textLayoutManager.offset(from: viewportRange.location, to: viewportRange.endLocation)
    )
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
    }
}

/// img と、開いた details のカードのプレビュー。
struct EditorHTMLCardView_Previews: PreviewProvider {
    static var previews: some View {
        VStack {
            EditorHTMLCardView(lineText: "<img alt=\"夕焼けの写真\">", paperColor: .inkPaper, onToggle: {}, onEdit: {})
                .frame(height: 150)
            EditorHTMLCardView(
                lineText: "<details open><summary>病院メモ</summary></details>",
                paperColor: .inkPaper,
                onToggle: {},
                onEdit: {}
            )
            .frame(height: 48)
        }
        .padding()
        .background(Color.inkPaper)
    }
}
