import SwiftUI

#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif

/// 本文全体を1つのテキストビューで編集する。表示は markdown の記法を行単位で装飾し、
/// ソースは常に markdown 文字列 (text Binding) のまま持つ (issue #111)。
/// 行頭の Backspace での行結合・行途中の Return での分割・↑↓ 移動・行またぎの選択・undo は
/// テキストビュー標準の挙動として成立させる。記法の解釈と属性の組み立ては EditorMarkdownStyler が行う。
struct EditorTextView {
    /// 編集中の本文の markdown。
    @Binding var text: String
    /// 段落・チェックリストの文字の大きさ。設定「文字の大きさ」を反映する (見出しは見出しの書体で固定)。
    let bodyFontSize: CGFloat
}

/// テキストビューの端から本文までの余白。書きはじめの案内を本文の1行目に重ねる EditorPage からも使う。
/// 値は、ブロックごとの入力欄だった時の本文の余白と同じにし、作り替えで本文の位置が動かないようにしている。
let editorTextInset = CGSize(width: 28, height: 10)

/// チェックボックスの見た目の寸法。EditorCheckboxToggleStyle (SwiftUI 側) の見本(1j)の寸法と対応させる。
private let editorCheckboxBoxSize: CGFloat = 19

/// チェックボックスを描く。見た目は EditorCheckboxToggleStyle (完了は墨地+白チェック、
/// 未完了は角丸枠) と対応させる。bounds は記法「- [ ] 」の矩形で、ボックスは左寄せ・上下中央に置く。
/// 座標系は y 下向き (iOS の draw と flipped な NSView) を前提にする。
private func editorDrawCheckbox(context: CGContext?, bounds: CGRect, done: Bool) {
    guard let context else {
        return
    }
    let boxRect = CGRect(
        x: bounds.minX,
        y: bounds.midY - editorCheckboxBoxSize / 2,
        width: editorCheckboxBoxSize,
        height: editorCheckboxBoxSize
    )
    if done {
        context.addPath(CGPath(roundedRect: boxRect, cornerWidth: 5, cornerHeight: 5, transform: nil))
        context.setFillColor(EditorTextColor(Color.ink).cgColor)
        context.fillPath()
        // チェックマーク (SF Symbols を使わず線で描き、iOS / macOS で同じ形にする)。
        context.setStrokeColor(EditorTextColor(Color.inkPrimaryButtonText).cgColor)
        context.setLineWidth(2)
        context.setLineCap(.round)
        context.setLineJoin(.round)
        context.move(to: CGPoint(x: boxRect.minX + 4.5, y: boxRect.minY + 10))
        context.addLine(to: CGPoint(x: boxRect.minX + 8, y: boxRect.minY + 13.5))
        context.addLine(to: CGPoint(x: boxRect.minX + 14.5, y: boxRect.minY + 5.5))
        context.strokePath()
    } else {
        context.addPath(
            CGPath(
                roundedRect: boxRect.insetBy(dx: 0.75, dy: 0.75),
                cornerWidth: 4.25,
                cornerHeight: 4.25,
                transform: nil
            )
        )
        context.setStrokeColor(EditorTextColor(Color.ink).withAlphaComponent(0.35).cgColor)
        context.setLineWidth(1.5)
        context.strokePath()
    }
}

#if canImport(UIKit)

extension EditorTextView: UIViewRepresentable {
    /// 本文を入れて装飾したテキストビューを作り、通知とショートカットを Coordinator につなぐ。
    func makeUIView(context: Context) -> UITextView {
        // TextKit 2 スタックで生成する。layoutManager (TextKit 1) には触れず、
        // 位置計算は textLayoutManager で行う (TextKit 1 への内部フォールバックを防ぐ)。
        let textView = EditorUITextView(usingTextLayoutManager: true)
        textView.delegate = context.coordinator
        textView.backgroundColor = .clear
        textView.textContainerInset = UIEdgeInsets(
            top: editorTextInset.height,
            left: editorTextInset.width,
            bottom: editorTextInset.height,
            right: editorTextInset.width
        )
        textView.textContainer.lineFragmentPadding = 0
        textView.keyboardDismissMode = .interactive
        // 記法や HTML の引用符・ハイフンが自動置換 (スマート引用符・スマートダッシュ) で壊れないようにする。
        textView.smartQuotesType = .no
        textView.smartDashesType = .no
        // 単語の切り取り・貼り付けの時に前後の空白を足し引きする機能。「## 夕方から」の「夕方」を切り取ると「## 」の空白まで
        // 消えて見出しでなくなるため止める。
        textView.smartInsertDeleteType = .no
        textView.text = text
        textView.onLayout = { [weak coordinator = context.coordinator] in
            coordinator?.placeOverlays()
        }
        textView.onLayoutSizeChange = { [weak coordinator = context.coordinator] in
            coordinator?.updateOverlays()
        }
        context.coordinator.textView = textView
        context.coordinator.paperColor = context.environment.paperColor
        context.coordinator.restyleAll()
        textView.onWindowAttach = { [weak coordinator = context.coordinator] in
            coordinator?.startEditingAtEnd()
        }
        textView.onChecklistToggle = { [weak coordinator = context.coordinator] in
            coordinator?.toggleSelectedLines()
        }
        textView.onReturn = { [weak coordinator = context.coordinator] in
            // 編集を担う側が無い時は、標準の改行に任せる。
            coordinator?.continueChecklist() ?? false
        }
        return textView
    }

    /// 設定・自動ロック・外から変わった本文を、テキストビューに反映する。
    func updateUIView(_ textView: UITextView, context: Context) {
        context.coordinator.parent = self
        // 自動ロック中 (RootPage が .disabled を適用し isEnabled が false) は編集とタップを止め、
        // ロック画面の裏で本文が変わらないようにする。
        if textView.isEditable != context.environment.isEnabled {
            textView.isEditable = context.environment.isEnabled
            textView.isUserInteractionEnabled = context.environment.isEnabled
            if !context.environment.isEnabled {
                textView.resignFirstResponder()
            }
        }
        // IME 変換中 (markedTextRange != nil) は外部からの text 差し替えをしない (issue #86 と同じ理由)。
        if textView.markedTextRange == nil, textView.text != text {
            textView.text = text
            // 差し替える前の位置で記録された取り消しを、新しい本文へ当てさせない。
            textView.undoManager?.removeAllActions()
            context.coordinator.restyleAll()
        }
        if context.coordinator.styledBodyFontSize != bodyFontSize {
            context.coordinator.restyleAll()
        }
        if context.coordinator.paperColor != context.environment.paperColor {
            context.coordinator.paperColor = context.environment.paperColor
            context.coordinator.updateOverlays()
        }
    }

    /// テキストビューの変化を本文へ書き戻す Coordinator を作る。
    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    /// テキストビューと markdown Binding・装飾・チェックボックスとカードのオーバーレイをつなぐ。
    final class Coordinator: NSObject, UITextViewDelegate {
        /// 今の representable の値。更新のたびに差し替わる。
        var parent: EditorTextView
        /// 編集しているテキストビュー。
        weak var textView: UITextView?
        /// 現在の装飾が使っている文字の大きさ。設定「文字の大きさ」の変更を検知して引き直すための目印。
        var styledBodyFontSize: CGFloat = 0
        /// 直前の編集で文字が入った範囲。textViewDidChange で装飾を引き直す行の特定に使う。
        var editedRange: NSRange?
        /// 記法を生で見せている行の範囲。カーソル移動で隠し直す行の特定に使う。
        var revealedLineRange = NSRange(location: 0, length: 0)
        /// チェックボックスのオーバーレイ。行数の増減に合わせて使い回す。
        var checkboxViews: [EditorCheckboxOverlayView] = []
        /// チェックボックスを重ねる行。checkboxViews と先頭から対応する。
        var boxes: [EditorChecklistBox] = []
        /// カードを重ねる行。cardControllers と先頭から対応する。
        var cards: [EditorHTMLCard] = []
        /// img・details のカードのオーバーレイ。行数の増減に合わせて使い回す。
        var cardControllers: [UIHostingController<EditorHTMLCardView>] = []
        /// カードの地に使う紙の色。初期値は、テキストビューを作る時に環境の値で置き換わるまでの仮の色。
        var paperColor: Color = .inkPaper

        /// 最初の representable の値を受け取る。クラスには memberwise initializer が無いため書く。
        init(parent: EditorTextView) {
            self.parent = parent
        }

        /// IME 変換中 (未確定) のテキストの範囲。変換中の行は装飾を引き直さない。
        private var markedRange: NSRange? {
            guard let textView, let markedTextRange = textView.markedTextRange else {
                return nil
            }
            return NSRange(
                location: textView.offset(from: textView.beginningOfDocument, to: markedTextRange.start),
                length: textView.offset(from: markedTextRange.start, to: markedTextRange.end)
            )
        }

        /// 日記の続きをすぐ書けるよう、本文の末尾へキャレットを置いてフォーカスする。
        /// 自動ロック中は、ロック画面の裏へキー入力が届かないように何もしない。
        func startEditingAtEnd() {
            guard let textView, textView.isEditable else {
                return
            }
            textView.selectedRange = NSRange(location: (textView.text as NSString).length, length: 0)
            textView.becomeFirstResponder()
        }

        /// 本文全体の装飾を引き直す。開いた直後・本文の差し替え・文字の大きさの変更で使う。
        func restyleAll() {
            guard let textView else {
                return
            }
            restyle(range: NSRange(location: 0, length: (textView.text as NSString).length))
        }

        /// range を含む段落の装飾を引き直し、カーソル行の記録・チェックボックスとカード・入力属性も追随させる。
        private func restyle(range: NSRange) {
            guard let textView else {
                return
            }
            styledBodyFontSize = parent.bodyFontSize
            editorRestyle(
                textStorage: textView.textStorage,
                range: range,
                bodyFontSize: parent.bodyFontSize,
                selectedRange: textView.selectedRange,
                markedRange: markedRange
            )
            revealedLineRange = (textView.text as NSString).lineRange(for: clampedSelectedRange())
            updateTypingAttributes()
            updateOverlays()
        }

        /// 本文の長さに収めた選択範囲。装飾の引き直しの途中で選択が本文の外を指す瞬間があっても落ちないようにする。
        func clampedSelectedRange() -> NSRange {
            guard let textView else {
                return NSRange(location: 0, length: 0)
            }
            let length = (textView.text as NSString).length
            let location = min(textView.selectedRange.location, length)
            return NSRange(location: location, length: min(textView.selectedRange.length, length - location))
        }

        /// キャレットのある行の装飾を次の入力へも引き継ぐ。IME の変換中テキストが
        /// (変換中は装飾を引き直さないため) 行の書体と違う書体で出るのを防ぐ。
        private func updateTypingAttributes() {
            guard let textView else {
                return
            }
            let nsText = textView.text as NSString
            let contentRange = editorLineContentRange(
                lineRange: nsText.lineRange(for: clampedSelectedRange()),
                text: nsText
            )
            textView.typingAttributes =
                editorLineAttributes(
                    lineText: nsText.substring(with: contentRange),
                    lineRange: contentRange,
                    bodyFontSize: parent.bodyFontSize,
                    revealsSyntax: true
                ).lineAttributes
        }

        /// カードを、editorHTMLCards が列挙する行に合わせて作り直し、行の位置へ並べる。
        /// 本文全体の配置は、先に呼ばれる updateCheckboxes が確定させている。
        func updateCards() {
            guard let textView else {
                return
            }
            cards = editorHTMLCards(text: textView.text as NSString, selectedRange: textView.selectedRange)
            for (index, card) in cards.enumerated() {
                if index >= cardControllers.count {
                    let controller = UIHostingController(rootView: cardView(card: card))
                    controller.view.backgroundColor = .clear
                    // 画面の端の余白を避ける位置調整をさせず、行の位置にそのまま置く。
                    controller.safeAreaRegions = []
                    cardControllers.append(controller)
                    textView.addSubview(controller.view)
                }
                cardControllers[index].rootView = cardView(card: card)
            }
            placeCards()
        }

        /// チェックボックスとカードを、今の配置での行の位置に置き直す。
        func placeOverlays() {
            placeCheckboxes()
            placeCards()
        }

        /// チェックボックスを、今の配置での記法の位置に置く。配置が確定していない行のものは隠す。
        func placeCheckboxes() {
            guard let textView, let textLayoutManager = textView.textLayoutManager else {
                return
            }
            for (index, view) in checkboxViews.enumerated() {
                if index < boxes.count,
                    let syntaxFrame = editorTextFrame(textLayoutManager: textLayoutManager, range: boxes[index].syntaxRange)
                {
                    view.isHidden = false
                    view.frame = syntaxFrame.offsetBy(dx: textView.textContainerInset.left, dy: textView.textContainerInset.top)
                } else {
                    view.isHidden = true
                }
            }
        }

        /// カードを、今の配置での行の位置に置く。配置が確定していない行のものは隠す。
        private func placeCards() {
            guard let textView, let textLayoutManager = textView.textLayoutManager else {
                return
            }
            for (index, controller) in cardControllers.enumerated() {
                if index < cards.count,
                    let lineFrame = editorLineFrame(textLayoutManager: textLayoutManager, location: cards[index].lineRange.location)
                {
                    controller.view.isHidden = false
                    controller.view.frame = CGRect(
                        x: textView.textContainerInset.left,
                        y: textView.textContainerInset.top + lineFrame.minY + editorHTMLCardVerticalSpacing,
                        width: textView.textContainer.size.width,
                        height: editorHTMLCardHeight(lineText: cards[index].lineText)
                    )
                } else {
                    controller.view.isHidden = true
                }
            }
        }

        /// card の行の末尾へキャレットを置き、HTML を生で見せて編集できるようにする。自動ロック中と変換中は何もしない。
        func startEditing(card: EditorHTMLCard) {
            guard let textView, textView.isEditable, markedRange == nil else {
                return
            }
            textView.becomeFirstResponder()
            textView.selectedRange = NSRange(location: NSMaxRange(card.lineRange), length: 0)
            textView.scrollRangeToVisible(textView.selectedRange)
        }

        /// チェックボックスを、カーソルの無いチェックリスト行に合わせて作り直す。位置は placeCheckboxes で決める。
        func updateCheckboxes() {
            guard let textView, let textLayoutManager = textView.textLayoutManager else {
                return
            }
            boxes = editorChecklistBoxes(text: textView.text as NSString, selectedRange: textView.selectedRange)
            for (index, box) in boxes.enumerated() {
                if index >= checkboxViews.count {
                    checkboxViews.append(EditorCheckboxOverlayView())
                    textView.addSubview(checkboxViews[index])
                }
                checkboxViews[index].done = box.done
                checkboxViews[index].itemText = box.itemText
                checkboxViews[index].onToggle = { [weak self] in
                    self?.toggleChecklistItem(syntaxRange: box.syntaxRange)
                }
                checkboxViews[index].setNeedsDisplay()
            }
            // 画面外の行は概算の高さで置かれ、置いた後に確定して位置が動く (iOS 26.5 で実測)。先に全体の配置を
            // 確定させて動かないようにし、見えている文字も確定した位置に描き直させる。
            textLayoutManager.ensureLayout(for: textLayoutManager.documentRange)
            placeCheckboxes()
            textView.setNeedsLayout()
        }

        /// チェックリスト行の「[ ]」⇔「[x]」を裏返す。文字数が変わらない置換のため、キャレットは動かさない。
        func toggleChecklistItem(syntaxRange: NSRange) {
            // 自動ロック中は、タップを受けない間も読み上げの操作 (accessibilityActivate) が届きうるため止める。
            guard let textView, textView.isEditable else {
                return
            }
            let nsText = textView.text as NSString
            // 完了状態の文字は記法「- [x] 」の「[」の次 = 記法の先頭から3文字目。
            let stateRange = NSRange(location: syntaxRange.location + 3, length: 1)
            if NSMaxRange(stateRange) > nsText.length {
                return
            }
            guard let start = textView.position(from: textView.beginningOfDocument, offset: stateRange.location),
                let end = textView.position(from: textView.beginningOfDocument, offset: NSMaxRange(stateRange)),
                let textRange = textView.textRange(from: start, to: end)
            else {
                return
            }
            // undo に乗る置換経路 (UITextInput.replace) を通し、置換後もキャレット位置を保つ。
            let selectedTextRange = textView.selectedTextRange
            textView.replace(textRange, withText: nsText.substring(with: stateRange).lowercased() == "x" ? " " : "x")
            textView.selectedTextRange = selectedTextRange
            parent.text = textView.text
            restyle(range: stateRange)
        }

        /// 打った Return で、チェックリストの項目を続けるかリストを終える。普通の改行に任せる時は false を返す。
        func continueChecklist() -> Bool {
            guard let textView, textView.isEditable, textView.markedTextRange == nil,
                let edit = editorReturnEdit(text: textView.text as NSString, selectedRange: clampedSelectedRange())
            else {
                return false
            }
            apply(edit: edit)
            textView.scrollRangeToVisible(edit.selectedRange)
            return true
        }

        /// 選択している行のチェックボックスを切り替える (⌘Return・⌘L)。変換中は確定前の文字を壊さないよう何もしない。
        func toggleSelectedLines() {
            guard let textView, textView.markedTextRange == nil,
                let edit = editorChecklistToggleEdit(text: textView.text as NSString, selectedRange: clampedSelectedRange())
            else {
                return
            }
            apply(edit: edit)
            textView.scrollRangeToVisible(edit.selectedRange)
        }

        /// 本文の位置で表した range を、UITextInput の範囲に変換する。本文の外を指す時は nil を返す。
        private func textRange(range: NSRange) -> UITextRange? {
            guard let textView else {
                return nil
            }
            return textView.position(from: textView.beginningOfDocument, offset: range.location).flatMap { start in
                textView.position(from: start, offset: range.length).flatMap { textView.textRange(from: start, to: $0) }
            }
        }

        /// 入力支援と details の開閉の置き換えを、取り消しに乗る経路で適用する。自動ロック中は本文を変えない。
        func apply(edit: EditorTextEdit) {
            guard let textView, textView.isEditable, let textRange = textRange(range: edit.range) else {
                return
            }
            textView.replace(textRange, withText: edit.replacement)
            textView.selectedRange = edit.selectedRange
            parent.text = textView.text
            restyle(range: NSRange(location: edit.range.location, length: (edit.replacement as NSString).length))
        }

        // MARK: UITextViewDelegate

        /// 文字の置き換えをそのまま許すかを返す。CR を含む文字は、LF にそろえて自分で入れて false を返す。
        func textView(_ textView: UITextView, shouldChangeTextIn range: NSRange, replacementText replacement: String) -> Bool {
            // Windows 由来のクリップボード等の CRLF・CR は、markdown のソースを LF で保つため貼り付け時に揃える。
            if replacement.contains("\r") {
                if let start = textView.position(from: textView.beginningOfDocument, offset: range.location),
                    let end = textView.position(from: textView.beginningOfDocument, offset: NSMaxRange(range)),
                    let textRange = textView.textRange(from: start, to: end)
                {
                    let normalized = Block.normalizingNewlines(text: replacement)
                    textView.replace(textRange, withText: normalized)
                    parent.text = textView.text
                    restyle(range: NSRange(location: range.location, length: (normalized as NSString).length))
                }
                return false
            }
            editedRange = NSRange(location: range.location, length: (replacement as NSString).length)
            return true
        }

        /// 編集した本文を Binding へ書き戻し、変わった行の装飾を引き直す。
        func textViewDidChange(_ textView: UITextView) {
            parent.text = textView.text
            // 編集で文字が入った範囲に加えてキャレット行も引き直す。行の途中の Return では
            // 挿入された改行 (editedRange) の行だけでは分割後の後半行が漏れるため
            // (IME の変換中の更新・確定は shouldChangeTextIn を通らないため editedRange が無いこともある)。
            restyle(range: NSUnionRange(editedRange ?? clampedSelectedRange(), clampedSelectedRange()))
            editedRange = nil
        }

        /// キャレットが別の行へ移った時に、記法を見せる行を切り替える。
        func textViewDidChangeSelection(_ textView: UITextView) {
            let lineRange = (textView.text as NSString).lineRange(for: clampedSelectedRange())
            if lineRange != revealedLineRange {
                // 記法を隠し直す行 (元のカーソル行) と生で見せる行 (今のカーソル行) をまとめて引き直す。
                restyle(range: NSUnionRange(revealedLineRange, lineRange))
            }
        }

        /// 標準の編集メニューに「すべてコピー」を足して返す。
        func textView(_ textView: UITextView, editMenuForTextIn range: NSRange, suggestedActions: [UIMenuElement]) -> UIMenu? {
            // 「すべてコピー」を編集メニューの末尾に置く (issue #100)。
            UIMenu(
                children: suggestedActions + [
                    UIAction(title: String(localized: "Copy All"), image: UIImage(systemName: InkIcons.copyAll)) { _ in
                        editorCopyDraftToPasteboard(draftMarkdown: textView.text, pasteboard: .general)
                    }
                ]
            )
        }
    }
}

/// 配置の変化とショートカットをコーディネータへ伝えるテキストビュー。
final class EditorUITextView: UITextView {
    /// コピー・切り取りの書き込み先。nil の時は共有のペーストボードに書き込む。
    /// init(usingTextLayoutManager:) で作ると Swift で書いた初期値が入らず 0 で埋まる (iOS 27 の Simulator で実測) ため、
    /// 初期値を持たせず nil で表す。
    var copyPasteboard: UIPasteboard?
    /// 配置のたびに呼ばれる (大きさの変化・スクロール・行の高さの確定)。重ねた表示を行の位置に置き直すのに使う。
    var onLayout: (() -> Void)?
    /// 自身の大きさが変わった後の runloop で呼ばれる。幅が変わると行の折り返しと高さが変わるため、作り直しに使う。
    var onLayoutSizeChange: (() -> Void)?
    /// 画面を開いた時と、テンプレート一覧から戻った時に、window に付いた後で呼ばれる。
    var onWindowAttach: (() -> Void)?
    /// 前回レイアウト時の大きさ。スクロール (bounds の origin だけの変化) と区別する。
    private var layoutedSize: CGSize = .zero
    /// ハードウェアキーボードの ⌘Return・⌘L が押された時に呼ばれる。
    var onChecklistToggle: (() -> Void)?
    /// Return が押された時に呼ばれる。改行の代わりの編集を行ったら true を返す。
    var onReturn: (() -> Bool)?

    /// キーボードで打った文字を入れる。貼り付けと取り消しはここを通らないため、打った Return だけを見分けられる。
    override func insertText(_ text: String) {
        if text == "\n", onReturn?() == true {
            return
        }
        super.insertText(text)
    }

    /// 標準のショートカットに、選択している行のチェックボックスの切り替えを足して返す。
    override var keyCommands: [UIKeyCommand]? {
        (super.keyCommands ?? [])
            + ["\r", "l"].map { input in
                let command = UIKeyCommand(
                    title: String(localized: "Toggle Checkbox"),
                    action: #selector(toggleChecklist),
                    input: input,
                    modifierFlags: .command
                )
                // テキスト編集の標準の動きに先に使われると、切り替えが届かないため。
                command.wantsPriorityOverSystemBehavior = true
                return command
            }
    }

    /// 選択範囲の markdown。選択が無い時は空文字列。
    private var selectedMarkdown: String {
        (text as NSString).substring(with: selectedRange)
    }

    /// 選択範囲を markdown とリッチテキストの2表現でコピーする。標準のコピーは、記法を隠すための装飾 (透明な文字など) を
    /// リッチテキストとして渡すため使わない。
    override func copy(_ sender: Any?) {
        if !selectedMarkdown.isEmpty {
            editorCopyToPasteboard(
                markdown: selectedMarkdown,
                blocks: editorSelectionBlocks(text: text as NSString, selectedRange: selectedRange),
                pasteboard: copyPasteboard ?? .general
            )
        }
    }

    /// 選択範囲をコピーと同じ2表現で書き込んで取り除く。取り除くのは取り消しに乗る標準の切り取りに任せ、
    /// 標準が書き込んだ内容を後から置き換える。
    override func cut(_ sender: Any?) {
        let cutMarkdown = selectedMarkdown
        let cutBlocks = editorSelectionBlocks(text: text as NSString, selectedRange: selectedRange)
        super.cut(sender)
        if !cutMarkdown.isEmpty {
            editorCopyToPasteboard(markdown: cutMarkdown, blocks: cutBlocks, pasteboard: copyPasteboard ?? .general)
        }
    }

    /// ⌘Return・⌘L のショートカット。
    @objc func toggleChecklist() {
        onChecklistToggle?()
    }

    /// window に付いたことを onWindowAttach で知らせる。
    override func didMoveToWindow() {
        super.didMoveToWindow()
        // 付いた直後に first responder にしてもキーボードが上がらないため、次の runloop で知らせる。
        if window != nil {
            DispatchQueue.main.async { [weak self] in
                self?.onWindowAttach?()
            }
        }
    }

    /// 配置を onLayout で、大きさの変化を onLayoutSizeChange で知らせる。
    override func layoutSubviews() {
        super.layoutSubviews()
        onLayout?()
        if bounds.size != layoutedSize {
            layoutedSize = bounds.size
            // 配置の処理の最中に本文全体の配置を確定させないよう、次の runloop で知らせる (macOS では文字が消えた)。
            DispatchQueue.main.async { [weak self] in
                self?.onLayoutSizeChange?()
            }
        }
    }
}

/// チェックリスト行の記法「- [ ] 」に重ねて描画するチェックボックス。タップで完了を裏返す。
/// このビューがタッチを受け取るため、記法の上のタップでキャレットは動かない。
/// VoiceOver には項目名をラベルに持つオン/オフのトグルとして公開する。
final class EditorCheckboxOverlayView: UIView {
    /// 項目が完了しているか。
    var done: Bool = false {
        didSet {
            accessibilityTraits = done ? [.toggleButton, .selected] : [.toggleButton]
        }
    }
    /// 押された時に呼ばれる。完了の状態を裏返すのは呼ばれた側が行う。
    var onToggle: (() -> Void)?
    /// 項目の本文。VoiceOver がどの項目のチェックボックスかを読み上げられるようにする。
    var itemText: String = "" {
        didSet {
            accessibilityLabel = itemText
        }
    }

    /// タップの受け付け・透明背景・アクセシビリティの設定が必要なため上書きする。
    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        // 大きさは配置が確定した後に決まる。既定の伸縮では、決まる前に描いた絵が引き伸ばされる。
        contentMode = .redraw
        addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(handleTap)))
        isAccessibilityElement = true
        accessibilityTraits = [.toggleButton]
    }

    /// UIView のサブクラスに要求される。Storyboard からは使わない。
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    /// タップで onToggle を呼ぶ。
    @objc private func handleTap() {
        onToggle?()
    }

    /// VoiceOver の操作でも、タップと同じく onToggle を呼ぶ。
    override func accessibilityActivate() -> Bool {
        onToggle?()
        return true
    }

    /// done の状態のチェックボックスを、自身の大きさに合わせて描く。
    override func draw(_ rect: CGRect) {
        editorDrawCheckbox(context: UIGraphicsGetCurrentContext(), bounds: bounds, done: done)
    }
}

#else

extension EditorTextView: NSViewRepresentable {
    /// 本文を入れて装飾したテキストビューをスクロールビューに載せて作り、通知とショートカットを Coordinator につなぐ。
    func makeNSView(context: Context) -> NSScrollView {
        // TextKit 2 スタックで生成する。位置計算は textLayoutManager で行い、
        // layoutManager (TextKit 1) には触れない (TextKit 1 への内部フォールバックを防ぐ)。
        let textView = EditorNSTextView(usingTextLayoutManager: true)
        textView.delegate = context.coordinator
        textView.drawsBackground = false
        textView.allowsUndo = true
        // 装飾は NSAttributedString の属性で行うためリッチテキストにする。貼り付けで入った
        // 外部の装飾は、編集のたびの行単位の引き直し (setAttributes) が上書きして正規化する。
        textView.isRichText = true
        textView.importsGraphics = false
        // 「- [ ]」等の記法が自動置換 (スマート引用符・スマートダッシュ) で壊れないようにする。
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        // 単語の削除・貼り付けの時に前後の空白を足し引きする機能。「## 」「- [ ] 」の空白まで消えて記法が壊れるため止める。
        textView.smartInsertDeleteEnabled = false
        textView.textContainerInset = editorTextInset
        textView.textContainer?.lineFragmentPadding = 0
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.textContainer?.widthTracksTextView = true
        textView.string = text
        textView.onLayoutSizeChange = { [weak coordinator = context.coordinator] in
            coordinator?.updateOverlays()
        }
        context.coordinator.textView = textView
        context.coordinator.paperColor = context.environment.paperColor
        context.coordinator.restyleAll()

        let scrollView = NSScrollView()
        scrollView.documentView = textView
        scrollView.hasVerticalScroller = true
        scrollView.drawsBackground = false
        textView.onWindowAttach = { [weak coordinator = context.coordinator] in
            coordinator?.startEditingAtEnd()
            coordinator?.updateOverlays()
        }
        textView.onChecklistToggle = { [weak coordinator = context.coordinator] in
            coordinator?.toggleSelectedLines()
        }
        textView.onReturn = { [weak coordinator = context.coordinator] in
            // 編集を担う側が無い時は、標準の改行に任せる。
            coordinator?.continueChecklist() ?? false
        }
        return scrollView
    }

    /// 設定・自動ロック・外から変わった本文を、テキストビューに反映する。
    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        context.coordinator.parent = self
        guard let textView = scrollView.documentView as? NSTextView else {
            return
        }
        // 自動ロック中 (RootPage が .disabled を適用し isEnabled が false) は編集と選択を止め、
        // first responder も解放して、ロック画面の裏へ届くキー入力で本文が変わらないようにする。
        if textView.isEditable != context.environment.isEnabled {
            textView.isEditable = context.environment.isEnabled
            textView.isSelectable = context.environment.isEnabled
            if !context.environment.isEnabled, textView.window?.firstResponder === textView {
                textView.window?.makeFirstResponder(nil)
            }
        }
        // IME 変換中 (未確定テキストあり) は外部からの text 差し替えをしない (issue #86 と同じ理由)。
        if !textView.hasMarkedText(), textView.string != text {
            textView.string = text
            // 差し替える前の位置で記録された取り消しを、新しい本文へ当てさせない。
            context.coordinator.undoManager.removeAllActions()
            context.coordinator.restyleAll()
        }
        if context.coordinator.styledBodyFontSize != bodyFontSize {
            context.coordinator.restyleAll()
        }
        if context.coordinator.paperColor != context.environment.paperColor {
            context.coordinator.paperColor = context.environment.paperColor
            context.coordinator.updateOverlays()
        }
    }

    /// テキストビューの変化を本文へ書き戻す Coordinator を作る。
    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    /// テキストビューと markdown Binding・装飾・チェックボックスとカードのオーバーレイをつなぐ。
    final class Coordinator: NSObject, NSTextViewDelegate {
        /// 今の representable の値。更新のたびに差し替わる。
        var parent: EditorTextView
        /// 編集しているテキストビュー。
        weak var textView: NSTextView?
        /// 本文の編集だけを記録する取り消しの履歴。標準では window の履歴を使うが、テンプレート一覧を開いて
        /// window から外れている間も、本文の差し替えに合わせて消せるように持つ。
        let undoManager = UndoManager()
        /// 現在の装飾が使っている文字の大きさ。設定「文字の大きさ」の変更を検知して引き直すための目印。
        var styledBodyFontSize: CGFloat = 0
        /// 直前の編集で文字が入った範囲。textDidChange で装飾を引き直す行の特定に使う。
        var editedRange: NSRange?
        /// 記法を生で見せている行の範囲。カーソル移動で隠し直す行の特定に使う。
        var revealedLineRange = NSRange(location: 0, length: 0)
        /// チェックボックスのオーバーレイ。行数の増減に合わせて使い回す。
        var checkboxViews: [EditorCheckboxOverlayView] = []
        /// img・details のカードのオーバーレイ。行数の増減に合わせて使い回す。
        var cardViews: [NSHostingView<EditorHTMLCardView>] = []
        /// カードの地に使う紙の色。初期値は、テキストビューを作る時に環境の値で置き換わるまでの仮の色。
        var paperColor: Color = .inkPaper

        /// 最初の representable の値を受け取る。クラスには memberwise initializer が無いため書く。
        init(parent: EditorTextView) {
            self.parent = parent
            super.init()
            // UndoManager からの取り消し・やり直しでは textDidChange が呼ばれないため (macOS での実測)、履歴の通知で受ける。
            for name in [Notification.Name.NSUndoManagerDidUndoChange, .NSUndoManagerDidRedoChange] {
                NotificationCenter.default.addObserver(self, selector: #selector(undoManagerDidRestoreText), name: name, object: undoManager)
            }
        }

        /// 取り消し・やり直しで戻った本文を、markdown Binding と装飾へ反映する。
        @objc private func undoManagerDidRestoreText(_ notification: Notification) {
            guard let textView else {
                return
            }
            parent.text = textView.string
            editedRange = nil
            restyleAll()
        }

        /// IME 変換中 (未確定) のテキストの範囲。変換中の行は装飾を引き直さない。
        private var markedRange: NSRange? {
            guard let textView, textView.hasMarkedText() else {
                return nil
            }
            return textView.markedRange()
        }

        /// 日記の続きをすぐ書けるよう、本文の末尾へキャレットを置いてフォーカスする。
        /// 自動ロック中は、ロック画面の裏へキー入力が届かないように何もしない。
        func startEditingAtEnd() {
            guard let textView, textView.isEditable else {
                return
            }
            textView.setSelectedRange(NSRange(location: (textView.string as NSString).length, length: 0))
            textView.window?.makeFirstResponder(textView)
        }

        /// 本文全体の装飾を引き直す。開いた直後・本文の差し替え・文字の大きさの変更で使う。
        func restyleAll() {
            guard let textView else {
                return
            }
            restyle(range: NSRange(location: 0, length: (textView.string as NSString).length))
        }

        /// range を含む段落の装飾を引き直し、カーソル行の記録・チェックボックスとカード・入力属性も追随させる。
        private func restyle(range: NSRange) {
            guard let textView, let textStorage = textView.textStorage else {
                return
            }
            styledBodyFontSize = parent.bodyFontSize
            editorRestyle(
                textStorage: textStorage,
                range: range,
                bodyFontSize: parent.bodyFontSize,
                selectedRange: textView.selectedRange(),
                markedRange: markedRange
            )
            revealedLineRange = (textView.string as NSString).lineRange(for: clampedSelectedRange())
            updateTypingAttributes()
            updateOverlays()
        }

        /// 本文の長さに収めた選択範囲。装飾の引き直しの途中で選択が本文の外を指す瞬間があっても落ちないようにする。
        func clampedSelectedRange() -> NSRange {
            guard let textView else {
                return NSRange(location: 0, length: 0)
            }
            let length = (textView.string as NSString).length
            let location = min(textView.selectedRange().location, length)
            return NSRange(location: location, length: min(textView.selectedRange().length, length - location))
        }

        /// キャレットのある行の装飾を次の入力へも引き継ぐ。IME の変換中テキストが
        /// (変換中は装飾を引き直さないため) 行の書体と違う書体で出るのを防ぐ。
        private func updateTypingAttributes() {
            guard let textView else {
                return
            }
            let nsText = textView.string as NSString
            let contentRange = editorLineContentRange(
                lineRange: nsText.lineRange(for: clampedSelectedRange()),
                text: nsText
            )
            textView.typingAttributes =
                editorLineAttributes(
                    lineText: nsText.substring(with: contentRange),
                    lineRange: contentRange,
                    bodyFontSize: parent.bodyFontSize,
                    revealsSyntax: true
                ).lineAttributes
        }

        /// カードを、editorHTMLCards が列挙する行の位置へ並べ直す。
        func updateCards() {
            guard let textView, let textLayoutManager = textView.textLayoutManager else {
                return
            }
            let cards = editorHTMLCards(text: textView.string as NSString, selectedRange: textView.selectedRange())
            for (index, card) in cards.enumerated() {
                if index >= cardViews.count {
                    let view = NSHostingView(rootView: cardView(card: card))
                    // 大きさは行の幅と高さで決めるため、中身の大きさから決めさせない。
                    view.sizingOptions = []
                    cardViews.append(view)
                    textView.addSubview(view)
                }
                cardViews[index].rootView = cardView(card: card)
                let lineFrame = editorLineFrame(textLayoutManager: textLayoutManager, location: card.lineRange.location)
                cardViews[index].isHidden = lineFrame == nil
                // 行の位置や幅が取れない時の 0 は、上で隠すか幅が無いため画面に出ない値。
                cardViews[index].frame = CGRect(
                    x: textView.textContainerOrigin.x,
                    y: textView.textContainerOrigin.y + (lineFrame?.minY ?? 0) + editorHTMLCardVerticalSpacing,
                    width: textLayoutManager.textContainer?.size.width ?? 0,
                    height: editorHTMLCardHeight(lineText: card.lineText)
                )
            }
            for extraView in cardViews.dropFirst(cards.count) {
                extraView.isHidden = true
            }
        }

        /// card の行の末尾へキャレットを置き、HTML を生で見せて編集できるようにする。自動ロック中と変換中は何もしない。
        func startEditing(card: EditorHTMLCard) {
            guard let textView, textView.isEditable, markedRange == nil else {
                return
            }
            textView.window?.makeFirstResponder(textView)
            textView.setSelectedRange(NSRange(location: NSMaxRange(card.lineRange), length: 0))
            textView.scrollRangeToVisible(textView.selectedRange())
        }

        /// チェックボックスのオーバーレイを、カーソルの無いチェックリスト行の記法の位置へ並べ直す。
        func updateCheckboxes() {
            guard let textView, let textLayoutManager = textView.textLayoutManager else {
                return
            }
            textView.layoutSubtreeIfNeeded()
            // 画面外の行は概算の高さで置かれるため、チェックボックスの位置を求める前に全体の配置を確定させる。
            textLayoutManager.ensureLayout(for: textLayoutManager.documentRange)
            let boxes = editorChecklistBoxes(text: textView.string as NSString, selectedRange: textView.selectedRange())
            for (index, box) in boxes.enumerated() {
                let view: EditorCheckboxOverlayView
                if index < checkboxViews.count {
                    view = checkboxViews[index]
                } else {
                    view = EditorCheckboxOverlayView()
                    checkboxViews.append(view)
                    textView.addSubview(view)
                }
                if let syntaxFrame = editorTextFrame(textLayoutManager: textLayoutManager, range: box.syntaxRange) {
                    view.isHidden = false
                    view.frame = syntaxFrame.offsetBy(dx: textView.textContainerOrigin.x, dy: textView.textContainerOrigin.y)
                } else {
                    view.isHidden = true
                }
                view.done = box.done
                view.itemText = box.itemText
                view.onToggle = { [weak self] in
                    self?.toggleChecklistItem(syntaxRange: box.syntaxRange)
                }
                view.needsDisplay = true
            }
            for extraView in checkboxViews.dropFirst(boxes.count) {
                extraView.isHidden = true
            }
        }

        /// チェックリスト行の「[ ]」⇔「[x]」を裏返す。文字数が変わらない置換のため、キャレットは動かさない。
        func toggleChecklistItem(syntaxRange: NSRange) {
            guard let textView else {
                return
            }
            let nsText = textView.string as NSString
            // 完了状態の文字は記法「- [x] 」の「[」の次 = 記法の先頭から3文字目。
            let stateRange = NSRange(location: syntaxRange.location + 3, length: 1)
            if NSMaxRange(stateRange) > nsText.length {
                return
            }
            let replacement = nsText.substring(with: stateRange).lowercased() == "x" ? " " : "x"
            // undo に乗る標準の置換経路 (shouldChangeText → 置換 → didChangeText) を通す。
            if textView.shouldChangeText(in: stateRange, replacementString: replacement) {
                textView.textStorage?.replaceCharacters(in: stateRange, with: replacement)
                textView.didChangeText()
            }
        }

        /// 打った Return で、チェックリストの項目を続けるかリストを終える。普通の改行に任せる時は false を返す。
        func continueChecklist() -> Bool {
            guard let textView, textView.isEditable, !textView.hasMarkedText(),
                let edit = editorReturnEdit(text: textView.string as NSString, selectedRange: clampedSelectedRange())
            else {
                return false
            }
            apply(edit: edit)
            textView.scrollRangeToVisible(edit.selectedRange)
            return true
        }

        /// 選択している行のチェックボックスを切り替える (⌘Return・⌘L)。変換中は確定前の文字を壊さないよう何もしない。
        func toggleSelectedLines() {
            guard let textView, !textView.hasMarkedText(),
                let edit = editorChecklistToggleEdit(text: textView.string as NSString, selectedRange: clampedSelectedRange())
            else {
                return
            }
            apply(edit: edit)
            textView.scrollRangeToVisible(edit.selectedRange)
        }

        /// 入力支援と details の開閉の置き換えを、取り消しに乗る経路で適用する。自動ロック中は shouldChangeText が false を返し、本文を変えない。
        func apply(edit: EditorTextEdit) {
            guard let textView, textView.shouldChangeText(in: edit.range, replacementString: edit.replacement) else {
                return
            }
            textView.textStorage?.replaceCharacters(in: edit.range, with: edit.replacement)
            textView.didChangeText()
            textView.setSelectedRange(edit.selectedRange)
        }

        // MARK: NSTextViewDelegate

        /// テキストビューの編集を記録する履歴として、Coordinator が持つ undoManager を返す。
        func undoManager(for view: NSTextView) -> UndoManager? {
            undoManager
        }

        /// 文字の置き換えをそのまま許すかを返す。CR を含む文字は、LF にそろえて自分で入れて false を返す。
        func textView(_ textView: NSTextView, shouldChangeTextIn affectedCharRange: NSRange, replacementString: String?) -> Bool {
            // Windows 由来のクリップボード等の CRLF・CR は、markdown のソースを LF で保つため貼り付け時に揃える。
            if let replacementString, replacementString.contains("\r") {
                let normalized = Block.normalizingNewlines(text: replacementString)
                if textView.shouldChangeText(in: affectedCharRange, replacementString: normalized) {
                    textView.textStorage?.replaceCharacters(in: affectedCharRange, with: normalized)
                    textView.didChangeText()
                }
                return false
            }
            editedRange = NSRange(location: affectedCharRange.location, length: ((replacementString ?? "") as NSString).length)
            return true
        }

        /// 編集した本文を Binding へ書き戻し、変わった行の装飾を引き直す。
        func textDidChange(_ notification: Notification) {
            guard let textView else {
                return
            }
            parent.text = textView.string
            // 編集で文字が入った範囲に加えてキャレット行も引き直す。行の途中の Return では
            // 挿入された改行 (editedRange) の行だけでは分割後の後半行が漏れるため
            // (IME の変換中の更新・確定は shouldChangeTextIn を通らない場合があるため editedRange が無いこともある)。
            restyle(range: NSUnionRange(editedRange ?? clampedSelectedRange(), clampedSelectedRange()))
            editedRange = nil
        }

        /// キャレットが別の行へ移った時に、記法を見せる行を切り替える。
        func textViewDidChangeSelection(_ notification: Notification) {
            guard let textView else {
                return
            }
            let lineRange = (textView.string as NSString).lineRange(for: clampedSelectedRange())
            if lineRange != revealedLineRange {
                // 記法を隠し直す行 (元のカーソル行) と生で見せる行 (今のカーソル行) をまとめて引き直す。
                restyle(range: NSUnionRange(revealedLineRange, lineRange))
            }
        }
    }
}

/// 右クリックメニューへ「すべてコピー」を足し、レイアウトの変化をコーディネータへ伝えるテキストビュー。
final class EditorNSTextView: NSTextView {
    /// 自身の大きさが変わった後の runloop で呼ばれる。チェックボックスとカードの並べ直しに使う。
    var onLayoutSizeChange: (() -> Void)?
    /// 画面を開いた時と、テンプレート一覧から戻った時に、window に付いた後で呼ばれる。
    /// 一覧を開いている間に本文や幅が変わることがあるため、チェックボックスとカードの並べ直しにも使う。
    var onWindowAttach: (() -> Void)?
    /// ⌘Return・⌘L が押された時に呼ばれる。
    var onChecklistToggle: (() -> Void)?
    /// Return が押された時に呼ばれる。改行の代わりの編集を行ったら true を返す。
    var onReturn: (() -> Bool)?
    /// 前回レイアウト時の大きさ。大きさが変わった時だけ通知するための目印。
    private var layoutedSize: CGSize = .zero

    /// Return を押した時の改行。貼り付けと取り消しはここを通らないため、打った Return だけを見分けられる。
    override func insertNewline(_ sender: Any?) {
        if onReturn?() == true {
            return
        }
        super.insertNewline(sender)
    }

    /// フォーカスがある時の ⌘Return・⌘L で、選択している行のチェックボックスを切り替える。
    /// テンキーの Enter は Return と別の文字 (U+0003) を送るため、Return と同じに扱う。
    /// かな入力でも ⌘L と判定できるよう、⌘ を押した時に入る文字で見分ける。
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if window?.firstResponder === self,
            event.modifierFlags.intersection([.command, .shift, .option, .control]) == .command,
            let characters = event.characters(byApplyingModifiers: .command), ["\r", "\u{3}", "l"].contains(characters)
        {
            onChecklistToggle?()
            return true
        }
        return super.performKeyEquivalent(with: event)
    }

    /// 大きさの変化を onLayoutSizeChange で知らせる。
    override func layout() {
        super.layout()
        if frame.size != layoutedSize {
            layoutedSize = frame.size
            // 配置の処理の最中に本文全体の配置を確定させると、本文の文字が描かれなくなった (macOS 26.6 で実測)。
            // 配置が終わった次の runloop で並べ直し、見えている範囲を描き直させる。
            DispatchQueue.main.async { [weak self] in
                self?.onLayoutSizeChange?()
                self?.needsLayout = true
                self?.needsDisplay = true
            }
        }
    }

    /// 変換中の文字が変わるたびに delegate へ知らせ、編集中の本文にも入れる。知らせないと、変換中に
    /// テンプレート一覧を開いた時や自動ロックがかかった時に、変換中の文字が本文に残らない。
    override func setMarkedText(_ string: Any, selectedRange: NSRange, replacementRange: NSRange) {
        super.setMarkedText(string, selectedRange: selectedRange, replacementRange: replacementRange)
        delegate?.textDidChange?(Notification(name: NSText.didChangeNotification, object: self))
    }

    /// window から外れる前に、変換中の文字を確定させる。
    override func viewWillMove(toWindow newWindow: NSWindow?) {
        // テンプレート一覧を開くと window から外れる。変換中の文字を残したまま外れると、変換中は本文を
        // 差し替えない決まりのため、選んだテンプレートの本文が入らない。外れる前に変換を確定させる。
        if newWindow == nil, hasMarkedText() {
            unmarkText()
            inputContext?.discardMarkedText()
        }
        super.viewWillMove(toWindow: newWindow)
    }

    /// window に付いたことを onWindowAttach で知らせる。
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        // 付いた直後は幅が確定しておらず first responder にもできないため、次の runloop で知らせる。
        if window != nil {
            DispatchQueue.main.async { [weak self] in
                self?.onWindowAttach?()
            }
        }
    }

    /// 標準の子要素に、表示中のチェックボックスとカードを足して返す。NSTextView は重ねたビューを子要素に含めず
    /// (macOS 26.6 で実測)、足さないと VoiceOver から届かない。
    override func accessibilityChildren() -> [Any]? {
        (super.accessibilityChildren() ?? [])
            + subviews.filter { ($0 is EditorCheckboxOverlayView || $0 is NSHostingView<EditorHTMLCardView>) && !$0.isHidden }
    }

    /// 選択範囲のコピー・切り取り・ドラッグで書き出す形式。
    override var writablePasteboardTypes: [NSPasteboard.PasteboardType] {
        [.rtf, .string]
    }

    /// 選択範囲を markdown とリッチテキストの2表現で pboard へ書き込む。標準の実装は、記法を隠すための装飾
    /// (透明な文字など) をリッチテキストとして渡すため使わない。
    override func writeSelection(to pboard: NSPasteboard, types: [NSPasteboard.PasteboardType]) -> Bool {
        let selectedMarkdown =
            selectedRanges
            .map { (string as NSString).substring(with: $0.rangeValue) }
            .joined(separator: "\n")
        if selectedMarkdown.isEmpty {
            return false
        }
        editorCopyToPasteboard(
            markdown: selectedMarkdown,
            blocks: selectedRanges.flatMap { editorSelectionBlocks(text: string as NSString, selectedRange: $0.rangeValue) },
            pasteboard: pboard
        )
        return true
    }

    /// ドラッグで落とされた時などに読み取る形式。標準がリッチテキストを選ぶ時、プレーンテキスト (markdown) もあればそちらにする。
    /// リッチテキストは記法を落とした表示用の文字列のため、本文の中で選択範囲を動かしただけで記法が消える。
    /// 許される形式がリッチテキストだけの時も同じ。ファイルや URL など、リッチテキスト以外が選ばれる時は変えない。
    override func preferredPasteboardType(
        from availableTypes: [NSPasteboard.PasteboardType],
        restrictedToTypesFrom allowedTypes: [NSPasteboard.PasteboardType]?
    ) -> NSPasteboard.PasteboardType? {
        let preferredType = super.preferredPasteboardType(from: availableTypes, restrictedToTypesFrom: allowedTypes)
        // OS は古い名前の形式で問い合わせ・返答する (macOS 27 でドラッグを落として実測) ため、新旧の両方の名前で見る。
        if [
            .rtf, .rtfd, .html, .init("NeXT Rich Text Format v1.0 pasteboard type"), .init("NeXT RTFD pasteboard type"),
            .init("Apple HTML pasteboard type"),
        ].contains(preferredType) {
            return super.preferredPasteboardType(
                from: availableTypes,
                restrictedToTypesFrom: [.string, .init("NSStringPboardType")]
            ) ?? preferredType
        }
        return preferredType
    }

    /// リッチテキストがあっても、プレーンテキスト (markdown) を貼り付ける。
    override func paste(_ sender: Any?) {
        // コピーと「すべてコピー」はプレーンテキスト (markdown) とリッチテキストの2表現を書き込む。
        // isRichText の NSTextView は RTF を選ぶが、RTF は記法を落とした表示用の文字列のため、
        // 貼り付けると markdown ソースとして再解釈できなくなる。貼り付けは常にプレーンを使う。
        pasteAsPlainText(sender)
    }

    /// 標準の右クリックメニューに「すべてコピー」を足して返す。
    override func menu(for event: NSEvent) -> NSMenu? {
        // 「すべてコピー」を OS のテキスト編集メニューの末尾に足す (issue #100)。
        let menu = super.menu(for: event)
        menu?.addItem(.separator())
        let copyAllItem = NSMenuItem(title: String(localized: "Copy All"), action: #selector(copyAllFromMenu(_:)), keyEquivalent: "")
        copyAllItem.target = self
        menu?.addItem(copyAllItem)
        return menu
    }

    /// 右クリックメニューの「すべてコピー」。本文全体を markdown とリッチテキストの2表現でコピーする。
    @objc private func copyAllFromMenu(_ sender: NSMenuItem) {
        editorCopyDraftToPasteboard(draftMarkdown: string, pasteboard: .general)
    }
}

/// チェックリスト行の記法「- [ ] 」に重ねて描画するチェックボックス。クリックで完了を裏返す。
/// このビューがクリックを受け取るため、記法の上のクリックでキャレットは動かない。
/// VoiceOver には項目名をラベルに持つチェックボックスとして公開する。
final class EditorCheckboxOverlayView: NSView {
    /// 項目が完了しているか。
    var done: Bool = false
    /// 押された時に呼ばれる。完了の状態を裏返すのは呼ばれた側が行う。
    var onToggle: (() -> Void)?
    /// 項目の本文。VoiceOver がどの項目のチェックボックスかを読み上げられるようにする。
    var itemText: String = ""

    /// テキストビュー (flipped) と同じ座標系で frame を扱うため上下反転にする。
    override var isFlipped: Bool {
        true
    }

    /// done の状態のチェックボックスを、自身の大きさに合わせて描く。
    override func draw(_ dirtyRect: NSRect) {
        editorDrawCheckbox(context: NSGraphicsContext.current?.cgContext, bounds: bounds, done: done)
    }

    /// クリックで onToggle を呼ぶ。
    override func mouseDown(with event: NSEvent) {
        onToggle?()
    }

    /// VoiceOver の読み上げの対象にする。
    override func isAccessibilityElement() -> Bool {
        true
    }

    /// VoiceOver にチェックボックスとして伝える。
    override func accessibilityRole() -> NSAccessibility.Role? {
        .checkBox
    }

    /// VoiceOver が読み上げる項目名。
    override func accessibilityLabel() -> String? {
        itemText
    }

    /// VoiceOver に伝えるオン/オフ。完了を 1、未完了を 0 で表す。
    override func accessibilityValue() -> Any? {
        done ? 1 : 0
    }

    /// VoiceOver の操作でも、クリックと同じく onToggle を呼ぶ。
    override func accessibilityPerformPress() -> Bool {
        onToggle?()
        return true
    }
}

#endif

// チェックボックスとカードの扱いのうち、iOS と macOS で同じもの。
extension EditorTextView.Coordinator {
    /// 本文に重ねるチェックボックスとカードを、今の本文と選択に合わせて並べ直す。
    func updateOverlays() {
        updateCheckboxes()
        updateCards()
    }

    /// card の表示。操作は、details の開閉と HTML の編集への移動につなぐ。
    private func cardView(card: EditorHTMLCard) -> EditorHTMLCardView {
        EditorHTMLCardView(
            lineText: card.lineText,
            paperColor: paperColor,
            onToggle: { [weak self] in
                self?.toggleDetails(card: card)
            },
            onEdit: { [weak self] in
                self?.startEditing(card: card)
            }
        )
    }

    /// details の開閉を切り替える。変換中は、文字数が変わって確定前の文字の位置がずれないよう何もしない。
    func toggleDetails(card: EditorHTMLCard) {
        if markedRange == nil, let edit = editorDetailsToggleEdit(card: card, selectedRange: clampedSelectedRange()) {
            apply(edit: edit)
        }
    }
}
