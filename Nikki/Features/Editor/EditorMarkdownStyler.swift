import SwiftUI

#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif

#if canImport(UIKit)
/// エディタの装飾に使うプラットフォームのフォント型。
typealias EditorTextFont = UIFont
/// エディタの装飾に使うプラットフォームの色型。
typealias EditorTextColor = UIColor
#else
/// エディタの装飾に使うプラットフォームのフォント型。
typealias EditorTextFont = NSFont
/// エディタの装飾に使うプラットフォームの色型。
typealias EditorTextColor = NSColor
#endif

/// markdown の1行に適用する装飾。EditorTextView が NSAttributedString の属性に変換する。
enum EditorLineStyle: Equatable {
    /// 見出し行。level は 1〜3。syntaxRange は行内の「# 」の範囲で、カーソルの無い行では表示上隠す。
    case heading(level: Int, syntaxRange: NSRange)
    /// チェックリスト行。syntaxRange は行内の「- [ ] 」の範囲で、カーソルの無い行では
    /// 文字を隠してチェックボックスを重ねて描画する。
    case checklistItem(done: Bool, syntaxRange: NSRange)
    /// img・details の行。HTML のまま見せる行 (editorHTMLLineRevealsSource) では生の HTML を等幅書体で見せ、
    /// ほかの行では隠してカードを重ねて表示する。
    case html
    /// 通常の段落行。
    case paragraph
}

/// 行のテキストから装飾を決める。行頭の記法のみ解釈し、どの記法を装飾するかの規則は
/// Block のパーサ (blocks(fromMarkdown:)) を通して判定する (インデント行を段落扱いにする等の
/// 規則を保存形式と一致させるため)。
func editorLineStyle(lineText: String) -> EditorLineStyle {
    switch Block.blocks(fromMarkdown: lineText).first {
    case .heading(_, let level, _):
        return .heading(
            level: level,
            syntaxRange: NSRange(location: 0, length: Block.headingPrefixes[level - 1].utf16.count)
        )
    case .checklist(_, let items):
        return .checklistItem(
            // パーサは項目の無いチェックリストを返さないため、false は使われない。使われても、終えていない項目を
            // 打ち消し線の付いた完了の見た目にしない方に倒す。
            done: items.first?.done ?? false,
            syntaxRange: NSRange(location: 0, length: Block.uncheckedPrefix.utf16.count)
        )
    case .image, .details:
        return .html
    case .paragraph, nil:
        return .paragraph
    }
}

/// Zen Kaku Gothic New をプラットフォームのフォント型で引く。フォントが読み込めない環境
/// (単体テストのホストなど) ではシステムフォントに落とす。
func editorFont(weight: InkFontWeight, size: CGFloat) -> EditorTextFont {
    // 同梱の書体が無い時も、見出しと本文の太さの違いが残るよう、同じ太さのシステムフォントにする。
    EditorTextFont(name: weight.postScriptName, size: size) ?? editorSystemFont(weight: weight, size: size)
}

/// weight と同じ太さのシステムフォント。
func editorSystemFont(weight: InkFontWeight, size: CGFloat) -> EditorTextFont {
    switch weight {
    case .regular: .systemFont(ofSize: size, weight: .regular)
    case .medium: .systemFont(ofSize: size, weight: .medium)
    case .bold: .systemFont(ofSize: size, weight: .bold)
    }
}

/// チェックリストの記法の文字間に足す幅。「- [ ] 」「- [x] 」「- [X] 」は幅が違い、項目の本文の始まる
/// 位置がずれるため、いちばん広い記法にそろえる。
/// - Parameter syntax: 行に実際に書かれている記法。
func editorChecklistSyntaxKern(syntax: String, bodyFontSize: CGFloat) -> CGFloat {
    let attributes: [NSAttributedString.Key: Any] = [.font: editorFont(weight: .regular, size: bodyFontSize)]
    let syntaxWidth = (syntax as NSString).size(withAttributes: attributes).width
    return
        ([Block.uncheckedPrefix, Block.checkedPrefix, Block.checkedPrefix.uppercased()]
        .map { ($0 as NSString).size(withAttributes: attributes).width }
        .reduce(syntaxWidth, max) - syntaxWidth) / CGFloat(syntax.utf16.count)
}

/// 1行に適用する属性のまとまり。範囲は行内ではなくドキュメント全体の位置で持ち、
/// EditorTextView がそのまま NSTextStorage へ適用できるようにする。
struct EditorLineAttributes {
    /// 行全体に適用する基本属性。
    var lineAttributes: [NSAttributedString.Key: Any]
    /// 記法の範囲。記法の無い行は nil。
    var syntaxRange: NSRange?
    /// 記法の範囲にだけ重ねる属性。記法の無い行は nil。
    var syntaxAttributes: [NSAttributedString.Key: Any]?
}

/// 1行分の装飾属性を組み立てる。文字は一切変えず、属性だけで表現する。
/// - Parameters:
///   - lineText: 行の文字 (改行は含まない)。
///   - lineRange: ドキュメント内での行の範囲 (改行は含まない)。
///   - bodyFontSize: 段落・チェックリストの文字の大きさ。設定「文字の大きさ」を反映する。
///   - revealsSyntax: 記法を生のまま見せるか。Obsidian の Live Preview と同じく、カーソルのある行では見せ、
///     離れた行では隠す。img・details の行では、カーソルが離れていても見せる行がある (editorHTMLLineRevealsSource)。
func editorLineAttributes(
    lineText: String,
    lineRange: NSRange,
    bodyFontSize: CGFloat,
    revealsSyntax: Bool
) -> EditorLineAttributes {
    let inkColor = EditorTextColor(Color.ink)
    let tertiaryColor = EditorTextColor(Color.inkTextTertiary)

    let paragraphStyle = NSMutableParagraphStyle()

    switch editorLineStyle(lineText: lineText) {
    case .heading(let level, let syntaxRange):
        return EditorLineAttributes(
            lineAttributes: [
                .font: editorFont(weight: EditorHeadingFont.weight(level: level), size: EditorHeadingFont.size(level: level)),
                .foregroundColor: inkColor,
                .paragraphStyle: paragraphStyle,
            ],
            syntaxRange: NSRange(location: lineRange.location + syntaxRange.location, length: syntaxRange.length),
            syntaxAttributes: revealsSyntax
                // カーソル行では記法を生で見せる。本文と紛れないようグレーにする。
                ? [.foregroundColor: tertiaryColor]
                // カーソルの無い行では記法を隠す。文字は残したまま、透明にしつつ極小フォントで
                // 幅も畳み、見出しの本文が行頭から始まるようにする。
                : [.foregroundColor: EditorTextColor.clear, .font: editorFont(weight: .regular, size: 0.1)]
        )
    case .checklistItem(let done, let syntaxRange):
        var lineAttributes: [NSAttributedString.Key: Any] = [
            .font: editorFont(weight: .regular, size: bodyFontSize),
            .foregroundColor: done ? tertiaryColor : inkColor,
            .paragraphStyle: paragraphStyle,
        ]
        if done {
            // 完了項目は打ち消し線 + 灰色 (カタログの EditorChecklistBlock と同じ見た目)。
            lineAttributes[.strikethroughStyle] = NSUnderlineStyle.single.rawValue
            lineAttributes[.strikethroughColor] = tertiaryColor
        }
        let syntaxKern = editorChecklistSyntaxKern(
            syntax: (lineText as NSString).substring(with: syntaxRange),
            bodyFontSize: bodyFontSize
        )
        return EditorLineAttributes(
            lineAttributes: lineAttributes,
            syntaxRange: NSRange(location: lineRange.location + syntaxRange.location, length: syntaxRange.length),
            syntaxAttributes: revealsSyntax
                ? [.foregroundColor: tertiaryColor, .strikethroughStyle: 0, .kern: syntaxKern]
                // カーソルの無い行では記法の文字を透明にする。フォントはそのまま保って記法ぶんの幅を
                // 確保し、その位置にチェックボックスを重ねて描画する (EditorTextView 側)。
                : [.foregroundColor: EditorTextColor.clear, .strikethroughStyle: 0, .kern: syntaxKern]
        )
    case .html:
        if !revealsSyntax {
            // 文字は残したまま透明かつ極小フォントにし、カードの高さを行に持たせる。長い行 (画像を直接書いた行など) が
            // 折り返すと、折り返した数だけ高さが増えるため、折り返さない。
            paragraphStyle.lineBreakMode = .byClipping
            paragraphStyle.minimumLineHeight = editorHTMLCardLineHeight(lineText: lineText)
            paragraphStyle.maximumLineHeight = paragraphStyle.minimumLineHeight
            return EditorLineAttributes(
                lineAttributes: [
                    .font: editorFont(weight: .regular, size: 0.1),
                    .foregroundColor: EditorTextColor.clear,
                    .paragraphStyle: paragraphStyle,
                ],
                syntaxRange: nil,
                syntaxAttributes: nil
            )
        }
        return EditorLineAttributes(
            lineAttributes: [
                // 生の HTML だとわかるよう等幅書体にする
                // (大きさは読み合わせやすいよう本文に合わせる)。
                .font: EditorTextFont.monospacedSystemFont(ofSize: bodyFontSize, weight: .regular),
                .foregroundColor: inkColor,
                .paragraphStyle: paragraphStyle,
            ],
            syntaxRange: nil,
            syntaxAttributes: nil
        )
    case .paragraph:
        // 段落の折り返し行の行間は見本(1i)の本文に合わせる。空行はブロックの区切りのため行間を足さない。
        if !lineText.isEmpty {
            paragraphStyle.lineSpacing = inkLineSpacing(fontSize: bodyFontSize, multiplier: 2.05)
        }
        return EditorLineAttributes(
            lineAttributes: [
                .font: editorFont(weight: .regular, size: bodyFontSize),
                .foregroundColor: inkColor,
                .paragraphStyle: paragraphStyle,
            ],
            syntaxRange: nil,
            syntaxAttributes: nil
        )
    }
}

/// 選択 (キャレット) がこの行の記法を生で見せる位置にあるか。キャレットはその行の中にあるとき、
/// 範囲選択はその行と交差するときに記法を見せる (Obsidian の Live Preview と同じ)。
/// キャレットの属する行は NSString.lineRange と同じ規則で決める。改行の直後は次の行、
/// 改行の無い最終行では文末のキャレットもその行になり、本文が改行で終わるときの文末は
/// その改行の後の空の行になる (1つ前の行を誤って見せない)。
/// - Parameter lineRange: 行末の改行を含む行の範囲。
func editorLineRevealsSyntax(lineRange: NSRange, selectedRange: NSRange, text: NSString) -> Bool {
    if selectedRange.length == 0 {
        return NSEqualRanges(
            lineRange,
            text.lineRange(for: NSRange(location: min(selectedRange.location, text.length), length: 0))
        )
    }
    return NSIntersectionRange(lineRange, selectedRange).length > 0
}

/// 行末の改行を除いた、行の文字の範囲。改行の無い最終行は lineRange のまま返す。
/// - Parameter lineRange: 行末の改行を含む行の範囲。
func editorLineContentRange(lineRange: NSRange, text: NSString) -> NSRange {
    var contentsEnd = 0
    text.getLineStart(nil, end: nil, contentsEnd: &contentsEnd, for: lineRange)
    return NSRange(location: lineRange.location, length: contentsEnd - lineRange.location)
}

/// range を含む段落の装飾を引き直す。文字は一切変更せず、属性だけを貼り直す。
/// IME 変換中の行 (markedRange と交差する行) は、変換中テキストの下線などの属性を壊さないよう触らない。
func editorRestyle(
    textStorage: NSTextStorage,
    range: NSRange,
    bodyFontSize: CGFloat,
    selectedRange: NSRange,
    markedRange: NSRange?
) {
    let nsText = textStorage.string as NSString
    let clampedLocation = min(max(0, range.location), nsText.length)
    let styleRange = nsText.paragraphRange(
        for: NSRange(
            location: clampedLocation,
            length: min(max(0, range.length), nsText.length - clampedLocation)
        )
    )

    textStorage.beginEditing()
    var location = styleRange.location
    // 空のドキュメントでも1周して抜ける (lineRange が空範囲を返すため while では回らない)。
    repeat {
        let lineRange = nsText.lineRange(for: NSRange(location: location, length: 0))
        location = NSMaxRange(lineRange) + (lineRange.length == 0 ? 1 : 0)
        if let markedRange, NSIntersectionRange(lineRange, markedRange).length > 0 {
            continue
        }
        let contentRange = editorLineContentRange(lineRange: lineRange, text: nsText)
        let lineText = nsText.substring(with: contentRange)
        let attributes = editorLineAttributes(
            lineText: lineText,
            lineRange: contentRange,
            bodyFontSize: bodyFontSize,
            revealsSyntax: editorLineStyle(lineText: lineText) == .html
                ? editorHTMLLineRevealsSource(lineRange: lineRange, selectedRange: selectedRange, text: nsText)
                : editorLineRevealsSyntax(lineRange: lineRange, selectedRange: selectedRange, text: nsText)
        )
        // 行末の改行にも行の属性を与え、行の高さと段落スタイルを行全体で一貫させる。
        textStorage.setAttributes(attributes.lineAttributes, range: lineRange)
        if let syntaxRange = attributes.syntaxRange, let syntaxAttributes = attributes.syntaxAttributes {
            textStorage.addAttributes(syntaxAttributes, range: syntaxRange)
        }
    } while location < NSMaxRange(styleRange)
    textStorage.endEditing()
}

/// range の文字が、本文の配置の中で占める矩形。range が本文の外の時と、画面から離れていて行の配置が
/// まだ確定していない (矩形が概算の) 時は nil を返す。
/// テキストビューの firstRect は、見えていない行・見え始めた行で空の矩形を返す (macOS 26.6・iOS 26.5 で実測)
/// ため、配置から直接求める。
func editorTextFrame(textLayoutManager: NSTextLayoutManager, range: NSRange) -> CGRect? {
    guard let start = textLayoutManager.location(textLayoutManager.documentRange.location, offsetBy: range.location),
        let textRange = NSTextRange(location: start, end: textLayoutManager.location(start, offsetBy: range.length)),
        textLayoutManager.textLayoutFragment(for: start)?.state == .layoutAvailable
    else {
        return nil
    }
    var frame: CGRect?
    textLayoutManager.enumerateTextSegments(in: textRange, type: .standard) { _, segmentFrame, _, _ in
        frame = segmentFrame
        return false
    }
    return frame
}

/// チェックボックスを重ねて描画するチェックリスト行の情報。
struct EditorChecklistBox: Equatable {
    /// 記法「- [ ] 」のドキュメント内の範囲。この矩形に重ねてチェックボックスを描く。
    var syntaxRange: NSRange
    /// 項目が完了しているか。
    var done: Bool
    /// 項目の本文 (記法より後ろの文字)。VoiceOver がチェックボックスを項目名で読み上げるために使う。
    var itemText: String
}

/// チェックボックスを重ねる行 (カーソルの無いチェックリスト行) を本文全体から列挙する。
/// カーソルのある行は記法を生で見せるため重ねない。
func editorChecklistBoxes(text: NSString, selectedRange: NSRange) -> [EditorChecklistBox] {
    var boxes: [EditorChecklistBox] = []
    var location = 0
    while location < text.length {
        let lineRange = text.lineRange(for: NSRange(location: location, length: 0))
        location = NSMaxRange(lineRange)
        if editorLineRevealsSyntax(lineRange: lineRange, selectedRange: selectedRange, text: text) {
            continue
        }
        let contentRange = editorLineContentRange(lineRange: lineRange, text: text)
        let lineText = text.substring(with: contentRange)
        if case .checklistItem(let done, let syntaxRange) = editorLineStyle(lineText: lineText) {
            boxes.append(
                EditorChecklistBox(
                    syntaxRange: NSRange(location: contentRange.location + syntaxRange.location, length: syntaxRange.length),
                    done: done,
                    itemText: (lineText as NSString).substring(from: syntaxRange.length)
                )
            )
        }
    }
    return boxes
}
