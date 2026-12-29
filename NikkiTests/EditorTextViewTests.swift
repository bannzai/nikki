import Foundation
import SwiftUI
import Testing

@testable import Nikki

/// 編集を始める時と保存する時の、本文の変換を検証する。
struct EditorDraftTests {
    @Test("本文があるときは、続きを書く空の行を末尾に足す")
    func draftAppendsEmptyLine() {
        #expect(editorDraftMarkdown(bodyMarkdown: "朝") == "朝\n\n")
        #expect(editorDraftMarkdown(bodyMarkdown: "朝\n") == "朝\n\n\n")
    }

    @Test("空の本文と、空の行で終わる本文には足さない")
    func draftKeepsBodyWithoutAppending() {
        #expect(editorDraftMarkdown(bodyMarkdown: "") == "")
        #expect(editorDraftMarkdown(bodyMarkdown: "朝\n\n") == "朝\n\n")
    }

    @Test("書かないまま保存すると、足した空の行は残らない")
    func unchangedDraftReturnsToBody() {
        #expect(editorBodyMarkdown(draftMarkdown: "# 朝\n\n- [ ] 麦茶\n- [x] 蚊取り線香\n\n") == "# 朝\n\n- [ ] 麦茶\n- [x] 蚊取り線香")
    }

    @Test("改行と空行は、書いたとおりに残る", arguments: ["朝\n昼", "朝\n\n昼", "朝\n\n\n昼", "# 朝\n- [ ] 麦茶\n昼"])
    func lineBreaksArePreserved(markdown: String) {
        #expect(editorBodyMarkdown(draftMarkdown: editorDraftMarkdown(bodyMarkdown: markdown)) == markdown)
    }

    @Test("前後の空白だけの行は保存せず、本文の途中の空白だけの行と行頭の字下げは残す")
    func blankBoundaryLinesAreDropped() {
        #expect(editorBodyMarkdown(draftMarkdown: " \n　朝\n \n昼\n \n\n") == "　朝\n \n昼")
        #expect(editorBodyMarkdown(draftMarkdown: "  ") == "")
    }

    @Test("記法だけが残った行は保存しない")
    func emptyBlocksAreDropped() {
        #expect(editorBodyMarkdown(draftMarkdown: "朝\n\n# \n\n- [ ] \n") == "朝")
        #expect(editorBodyMarkdown(draftMarkdown: "\n\n") == "")
    }
}

#if canImport(UIKit)
import UIKit

/// テキストビューの編集・選択の変化が、本文と装飾に反映されることを検証する。
@MainActor
struct EditorTextViewTests {
    /// markdown を編集中の、画面に出さないテキストビューと Coordinator。
    private struct Editing {
        /// 本文の書き戻し先。
        let source: Source
        /// 編集操作を加えるテキストビュー。
        let textView: EditorUITextView
        /// 検証の対象。
        let coordinator: EditorTextView.Coordinator

        /// Binding の書き戻しを受け取る入れ物。
        final class Source {
            /// 書き戻された本文。
            var markdown: String

            /// 最初の本文を受け取る。クラスには memberwise initializer が無いため書く。
            init(markdown: String) {
                self.markdown = markdown
            }
        }

        /// markdown を入れ、caretLocation にキャレットを置いた状態で作る。
        /// テキストビューと Coordinator を互いに結ぶ処理が要るため、memberwise ではなくカスタム init にする。
        init(markdown: String, caretLocation: Int) {
            let source = Source(markdown: markdown)
            self.source = source
            textView = EditorUITextView(usingTextLayoutManager: true)
            textView.frame = CGRect(x: 0, y: 0, width: 375, height: 600)
            coordinator = EditorTextView.Coordinator(
                parent: EditorTextView(
                    text: Binding(get: { source.markdown }, set: { source.markdown = $0 }),
                    bodyFontSize: 15
                )
            )
            textView.text = markdown
            textView.delegate = coordinator
            coordinator.textView = textView
            textView.selectedRange = NSRange(location: caretLocation, length: 0)
            coordinator.restyleAll()
        }

        /// location の文字の色が透明か (記法が隠れているか)。
        func isHidden(location: Int) -> Bool {
            textView.textStorage.attribute(.foregroundColor, at: location, effectiveRange: nil) as? UIColor == .clear
        }

        /// location の文字の大きさ。
        func fontSize(location: Int) -> CGFloat? {
            (textView.textStorage.attribute(.font, at: location, effectiveRange: nil) as? UIFont)?.pointSize
        }
    }

    @Test("チェックボックスを押すと完了が切り替わり、キャレットは動かない", arguments: ["- [ ] 麦茶", "- [x] 麦茶", "- [X] 麦茶"])
    func toggleChecklistItem(line: String) {
        let editing = Editing(markdown: line + "\n朝", caretLocation: 10)
        editing.coordinator.toggleChecklistItem(syntaxRange: NSRange(location: 0, length: 6))
        #expect(editing.source.markdown == (line == "- [ ] 麦茶" ? "- [x] 麦茶\n朝" : "- [ ] 麦茶\n朝"))
        #expect(editing.textView.selectedRange == NSRange(location: 10, length: 0))
    }

    @Test("本文の外を指すチェックボックスを押しても、本文は変わらない")
    func toggleOutsideTextDoesNothing() {
        let editing = Editing(markdown: "- [", caretLocation: 0)
        editing.coordinator.toggleChecklistItem(syntaxRange: NSRange(location: 0, length: 6))
        #expect(editing.source.markdown == "- [")
    }

    @Test("自動ロックで編集を止めている間は、読み上げの操作でもチェックが切り替わらない")
    func toggleWhileLockedDoesNothing() {
        let editing = Editing(markdown: "- [ ] 麦茶\n朝", caretLocation: 10)
        editing.textView.isEditable = false
        #expect(editing.coordinator.checkboxViews.first?.accessibilityActivate() == true)
        #expect(editing.source.markdown == "- [ ] 麦茶\n朝")
        editing.textView.isEditable = true
        #expect(editing.coordinator.checkboxViews.first?.accessibilityActivate() == true)
        #expect(editing.source.markdown == "- [x] 麦茶\n朝")
    }

    /// 折り返す段落とチェックリストが交互に続く、画面に収まらない本文。画面外の行の高さが概算とずれる。
    private var longMarkdown: String {
        (0..<100).map { String(repeating: "折り返す長い段落。", count: 6) + "\n- [ ] 項目 \($0)\n" }.joined()
    }

    /// editing のテキストビューを、アプリと同じ通知をつないで window に載せる。
    /// 画面に載せないと、OS が見える範囲だけを配置する動きにならない。
    private func hostingWindow(editing: Editing) -> UIWindow {
        editing.textView.onLayout = { [weak coordinator = editing.coordinator] in
            coordinator?.placeOverlays()
        }
        editing.textView.onLayoutSizeChange = { [weak coordinator = editing.coordinator] in
            coordinator?.updateOverlays()
        }
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 375, height: 600))
        window.rootViewController = UIViewController()
        window.rootViewController?.view.addSubview(editing.textView)
        window.isHidden = false
        waitForLayout(editing: editing)
        return window
    }

    /// 次の runloop に回した処理とスクロールの動きが終わるまで待つ。
    private func waitForLayout(editing: Editing) {
        // OS のスクロールの動きは 0.3 秒ほどで終わる。
        RunLoop.main.run(until: Date.now.addingTimeInterval(0.5))
        editing.textView.layoutIfNeeded()
    }

    /// 画面に丸ごと見えているチェックリスト行のすべてに、位置のそろったチェックボックスが出ていることを確かめる。
    private func expectCheckboxesOnVisibleLines(editing: Editing) {
        let textView = editing.textView
        let visibleIndices = editing.coordinator.boxes.indices.filter { index in
            // 上下の端で一部だけ見えている行を除くため、本文 (15pt) の 1 行の高さ約 22pt (書体の値で実測) より少し広く狭める。
            textView.position(from: textView.beginningOfDocument, offset: editing.coordinator.boxes[index].syntaxRange.location)
                .map { textView.bounds.insetBy(dx: 0, dy: 24).contains(textView.caretRect(for: $0)) } == true
        }
        #expect(!visibleIndices.isEmpty, "見えているチェックリスト行があること (bounds: \(textView.bounds))")
        for index in visibleIndices {
            let view = editing.coordinator.checkboxViews[index]
            #expect(!view.isHidden, "項目 \(index) のチェックボックスが出ること")
            // 端数のずれでは落とさず、隣の行 (約 22pt 先) に付いた時は必ず落ちる幅にする。
            #expect(
                textView.position(from: textView.beginningOfDocument, offset: editing.coordinator.boxes[index].syntaxRange.location)
                    .map { abs(textView.caretRect(for: $0).midY - view.frame.midY) < 4 } == true,
                "項目 \(index) のチェックボックスの位置が行とそろうこと"
            )
        }
    }

    @Test("画面の外の行のチェックボックスも、置いた時点で確定した位置にあり、行の順に重ならずに並ぶ")
    func checkboxesArePlacedOutsideVisibleArea() {
        let editing = Editing(markdown: longMarkdown, caretLocation: 0)
        #expect(editing.coordinator.checkboxViews.count == 100)
        #expect(editing.coordinator.checkboxViews.allSatisfy { !$0.isHidden && $0.frame.width > 0 })
        #expect(
            zip(editing.coordinator.checkboxViews, editing.coordinator.checkboxViews.dropFirst())
                .allSatisfy { $0.frame.maxY <= $1.frame.minY }
        )
        let placedFrames = editing.coordinator.checkboxViews.map(\.frame)
        editing.coordinator.placeCheckboxes()
        #expect(editing.coordinator.checkboxViews.map(\.frame) == placedFrames)
    }

    @Test("長い本文を下端から上へスクロールしても、見えているチェックリスト行にチェックボックスが出て、位置が行とそろう")
    func checkboxesFollowLinesWhileScrollingUp() {
        let editing = Editing(markdown: longMarkdown, caretLocation: 0)
        let window = hostingWindow(editing: editing)
        editing.textView.contentOffset.y = editing.textView.contentSize.height - editing.textView.bounds.height
        editing.textView.layoutIfNeeded()
        while editing.textView.contentOffset.y > 0 {
            expectCheckboxesOnVisibleLines(editing: editing)
            // 直前に見えていた行が残らず、毎回まだ見せていない行を確かめるよう、画面の高さ (600) より大きく動かす。
            editing.textView.contentOffset.y = max(0, editing.textView.contentOffset.y - 900)
            editing.textView.layoutIfNeeded()
        }
        window.isHidden = true
    }

    @Test("長い本文を貼り付けた直後に、見えているチェックリスト行にチェックボックスが出て、位置が行とそろう")
    func checkboxesAppearAfterPastingLongText() {
        let editing = Editing(markdown: "", caretLocation: 0)
        let window = hostingWindow(editing: editing)
        editing.textView.insertText(longMarkdown + "末尾")
        editing.textView.scrollRangeToVisible(editing.textView.selectedRange)
        waitForLayout(editing: editing)
        expectCheckboxesOnVisibleLines(editing: editing)
        window.isHidden = true
    }

    @Test("チェックリスト行で打った Return は次の項目を続け、空の項目の Return は記法を消す。ロック中は続けない")
    func returnContinuesAndEndsChecklist() {
        let editing = Editing(markdown: "- [x] 麦茶", caretLocation: 8)
        editing.textView.onReturn = { [weak coordinator = editing.coordinator] in
            coordinator?.continueChecklist() ?? false
        }
        editing.textView.isEditable = false
        #expect(!editing.coordinator.continueChecklist())
        editing.textView.isEditable = true
        editing.textView.insertText("\n")
        #expect(editing.source.markdown == "- [x] 麦茶\n- [ ] ")
        #expect(editing.textView.selectedRange == NSRange(location: 15, length: 0))
        editing.textView.insertText("\n")
        #expect(editing.source.markdown == "- [x] 麦茶\n")
        #expect(editing.textView.selectedRange == NSRange(location: 9, length: 0))
        // チェックリストの外では、普通の改行になる。
        editing.textView.insertText("\n")
        #expect(editing.textView.text == "- [x] 麦茶\n\n")
    }

    @Test("取り消しで戻る改行では、項目を続けない。改行でない文字は、そのまま入る")
    func restoredNewlineDoesNotContinueChecklist() throws {
        let editing = Editing(markdown: "- [ ] 麦茶\n朝", caretLocation: 9)
        editing.textView.onReturn = { [weak coordinator = editing.coordinator] in
            coordinator?.continueChecklist() ?? false
        }
        let window = hostingWindow(editing: editing)
        editing.textView.deleteBackward()
        #expect(editing.source.markdown == "- [ ] 麦茶朝")
        try #require(editing.textView.undoManager).undo()
        #expect(editing.source.markdown == "- [ ] 麦茶\n朝")
        editing.textView.selectedRange = NSRange(location: 8, length: 0)
        editing.textView.insertText("あ")
        #expect(editing.source.markdown == "- [ ] 麦茶あ\n朝")
        window.isHidden = true
    }

    @Test("画面に載せたエディタで、Return が項目を続け、ショートカットがチェックボックスを切り替える")
    func hostedEditorHandlesReturnAndShortcut() throws {
        let source = Editing.Source(markdown: "- [ ] 麦茶")
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 375, height: 600))
        window.rootViewController = UIHostingController(
            rootView: EditorTextView(text: Binding(get: { source.markdown }, set: { source.markdown = $0 }), bodyFontSize: 15)
        )
        window.makeKeyAndVisible()
        window.layoutIfNeeded()
        let textView = try #require(editorTextView(rootView: window))
        textView.selectedRange = NSRange(location: 8, length: 0)
        textView.insertText("\n")
        #expect(source.markdown == "- [ ] 麦茶\n- [ ] ")
        textView.onChecklistToggle?()
        #expect(source.markdown == "- [ ] 麦茶\n- [x] ")
        window.isHidden = true
    }

    @Test("紙の色が変わると、カードの地の色も変わる")
    func cardFollowsPaperColor() throws {
        let editor = EditorTextView(text: .constant("<img alt=\"夕焼け\">\n朝"), bodyFontSize: 15)
        let hostingController = UIHostingController(rootView: editor.environment(\.paperColor, .red))
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 375, height: 600))
        window.rootViewController = hostingController
        window.makeKeyAndVisible()
        window.layoutIfNeeded()
        let coordinator = try #require(editorTextView(rootView: window)?.delegate as? EditorTextView.Coordinator)
        // 最初の配置の後に予約される並べ直しを済ませ、色を変えた後の更新だけを見る。
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.5))
        coordinator.updateOverlays()
        #expect(coordinator.cardControllers.map(\.rootView.paperColor) == [.red])
        hostingController.rootView = editor.environment(\.paperColor, .blue)
        // SwiftUI の更新は、次の配置で届く。
        hostingController.view.setNeedsLayout()
        hostingController.view.layoutIfNeeded()
        #expect(coordinator.cardControllers.map(\.rootView.paperColor) == [.blue])
        window.isHidden = true
    }

    @Test("画面の下のカードから HTML の編集に移ると、折り返した行の末尾のキャレットが見える位置に来る")
    func editingFromCardRevealsCaret() {
        let editing = Editing(
            markdown: (0..<40).map { "段落 \($0)\n" }.joined()
                + "<img alt=\"写真\" src=\"" + String(repeating: "a b ", count: 400) + "\">\n朝",
            caretLocation: 0
        )
        let window = hostingWindow(editing: editing)
        UIView.performWithoutAnimation {
            editing.coordinator.cardControllers[0].rootView.onEdit()
        }
        #expect(
            window.bounds.contains(
                editing.textView.convert(
                    editing.textView.caretRect(for: editing.textView.selectedTextRange?.start ?? editing.textView.beginningOfDocument),
                    to: window
                )
            )
        )
        window.isHidden = true
    }

    /// rootView の下にあるエディタのテキストビュー。無い時は nil を返す。
    private func editorTextView(rootView: UIView) -> EditorUITextView? {
        rootView as? EditorUITextView ?? rootView.subviews.lazy.compactMap { editorTextView(rootView: $0) }.first
    }

    @Test("続けた項目の取り消しとやり直しが、本文に反映される")
    func continuedItemIsUndoable() throws {
        let editing = Editing(markdown: "- [ ] 麦茶", caretLocation: 8)
        let window = hostingWindow(editing: editing)
        #expect(editing.coordinator.continueChecklist())
        #expect(editing.source.markdown == "- [ ] 麦茶\n- [ ] ")
        let undoManager = try #require(editing.textView.undoManager)
        undoManager.undo()
        #expect(editing.source.markdown == "- [ ] 麦茶")
        undoManager.redo()
        #expect(editing.source.markdown == "- [ ] 麦茶\n- [ ] ")
        window.isHidden = true
    }

    @Test("ショートカットでキャレットの行のチェックボックスが切り替わる。ロック中は変わらない")
    func toggleSelectedLinesChangesCaretLine() {
        let editing = Editing(markdown: "朝\n昼", caretLocation: 3)
        editing.coordinator.toggleSelectedLines()
        #expect(editing.source.markdown == "朝\n- [ ] 昼")
        #expect(editing.textView.selectedRange == NSRange(location: 9, length: 0))
        editing.coordinator.toggleSelectedLines()
        #expect(editing.source.markdown == "朝\n- [x] 昼")
        editing.textView.isEditable = false
        editing.coordinator.toggleSelectedLines()
        #expect(editing.source.markdown == "朝\n- [x] 昼")
    }

    @Test("⌘Return と ⌘L のショートカットが、チェックボックスの切り替えを知らせる")
    func shortcutsRequestToggle() {
        let textView = EditorUITextView(usingTextLayoutManager: true)
        var toggleCount = 0
        textView.onChecklistToggle = { toggleCount += 1 }
        let commands = (textView.keyCommands ?? []).filter { $0.modifierFlags == .command && ["\r", "l"].contains($0.input) }
        #expect(commands.count == 2)
        for command in commands {
            textView.perform(command.action, with: command)
        }
        #expect(toggleCount == 2)
    }

    @Test("変換中は、Return で項目を続けず、ショートカットでも切り替わらない")
    func checklistInputIsIgnoredWhileComposing() {
        let editing = Editing(markdown: "- [ ] 朝", caretLocation: 7)
        editing.textView.setMarkedText("さくら", selectedRange: NSRange(location: 3, length: 0))
        #expect(editing.textView.markedTextRange != nil)
        #expect(!editing.coordinator.continueChecklist())
        editing.coordinator.toggleSelectedLines()
        #expect(editing.textView.text == "- [ ] 朝さくら")
    }

    @Test("画像と折りたたみの行はカードになり、カードから HTML の編集に移れる。その行のカードは消える")
    func cardsAreShownAndEditable() throws {
        let editing = Editing(markdown: "<img alt=\"夕焼け\">\n<details><summary>メモ</summary></details>\n朝", caretLocation: 58)
        #expect(editing.coordinator.cardControllers.filter { !$0.view.isHidden }.count == 2)
        editing.coordinator.startEditing(
            card: try #require(
                editorHTMLCards(text: editing.textView.text as NSString, selectedRange: editing.textView.selectedRange).first
            )
        )
        editing.coordinator.textViewDidChangeSelection(editing.textView)
        #expect(editing.textView.selectedRange == NSRange(location: 15, length: 0))
        #expect(editing.coordinator.cardControllers.filter { !$0.view.isHidden }.count == 1)
    }

    @Test("画面の外の行も含めて、チェックボックスとカードが、置いた時点で確定した位置にあり、行の順に重ならずに並ぶ")
    func overlaysArePlacedOutsideVisibleArea() {
        let editing = Editing(
            markdown: (0..<100).map { "段落 \($0)\n- [ ] 項目 \($0)\n<img alt=\"写真 \($0)\">\n" }.joined(),
            caretLocation: 0
        )
        let checkboxFrames = editing.coordinator.checkboxViews.filter { !$0.isHidden }.map(\.frame)
        let cardFrames = editing.coordinator.cardControllers.filter { !$0.view.isHidden }.map(\.view.frame)
        #expect(checkboxFrames.count == 100)
        #expect(cardFrames.count == 100)
        let frames = zip(checkboxFrames, cardFrames).flatMap { [$0, $1] }
        #expect(zip(frames, frames.dropFirst()).allSatisfy { $0.maxY <= $1.minY })
        editing.coordinator.placeOverlays()
        #expect(editing.coordinator.cardControllers.filter { !$0.view.isHidden }.map(\.view.frame) == cardFrames)
    }

    @Test("折りたたみの開閉を、取り消しとやり直しで行き来できる")
    func detailsToggleIsUndoable() throws {
        let editing = Editing(markdown: "<details><summary>メモ</summary></details>\n朝", caretLocation: 41)
        let window = hostingWindow(editing: editing)
        editing.coordinator.cardControllers[0].rootView.onToggle()
        #expect(editing.source.markdown == "<details open><summary>メモ</summary></details>\n朝")
        let undoManager = try #require(editing.textView.undoManager)
        undoManager.undo()
        #expect(editing.source.markdown == "<details><summary>メモ</summary></details>\n朝")
        undoManager.redo()
        #expect(editing.source.markdown == "<details open><summary>メモ</summary></details>\n朝")
        window.isHidden = true
    }

    @Test("折りたたみの開閉が本文に入る。ロック中は変わらない")
    func detailsToggleReachesSource() throws {
        let editing = Editing(markdown: "<details><summary>メモ</summary></details>\n朝", caretLocation: 41)
        editing.coordinator.toggleDetails(
            card: try #require(editorHTMLCards(text: editing.textView.text as NSString, selectedRange: editing.textView.selectedRange).first)
        )
        #expect(editing.source.markdown == "<details open><summary>メモ</summary></details>\n朝")
        #expect(editing.textView.selectedRange == NSRange(location: 46, length: 0))
        editing.textView.isEditable = false
        editing.coordinator.toggleDetails(
            card: try #require(editorHTMLCards(text: editing.textView.text as NSString, selectedRange: editing.textView.selectedRange).first)
        )
        #expect(editing.source.markdown == "<details open><summary>メモ</summary></details>\n朝")
    }

    @Test("カードの行を消すと、残ったカードの操作は残った行に効き、余ったカードは隠れる")
    func remainingCardActsOnItsOwnLine() {
        let editing = Editing(markdown: "<img alt=\"夕焼け\">\n<details><summary>メモ</summary></details>\n朝", caretLocation: 58)
        editing.textView.selectedRange = NSRange(location: 0, length: 16)
        editing.textView.deleteBackward()
        editing.textView.selectedRange = NSRange(location: 42, length: 0)
        editing.coordinator.textViewDidChangeSelection(editing.textView)
        #expect(editing.source.markdown == "<details><summary>メモ</summary></details>\n朝")
        #expect(editing.coordinator.cardControllers.map(\.view.isHidden) == [false, true])
        editing.coordinator.cardControllers[0].rootView.onToggle()
        #expect(editing.source.markdown == "<details open><summary>メモ</summary></details>\n朝")
        editing.coordinator.cardControllers[0].rootView.onEdit()
        #expect(editing.textView.selectedRange == NSRange(location: 45, length: 0))
    }

    @Test("変換中とロック中は、カードを押しても本文とキャレットが変わらない")
    func cardIsIgnoredWhileComposingOrLocked() {
        let editing = Editing(markdown: "<details><summary>メモ</summary></details>\n朝", caretLocation: 42)
        editing.textView.setMarkedText("さくら", selectedRange: NSRange(location: 3, length: 0))
        editing.coordinator.cardControllers[0].rootView.onToggle()
        editing.coordinator.cardControllers[0].rootView.onEdit()
        #expect(editing.textView.markedTextRange != nil)
        #expect(editing.textView.text == "<details><summary>メモ</summary></details>\n朝さくら")
        #expect(editing.textView.selectedRange == NSRange(location: 45, length: 0))
        editing.textView.unmarkText()
        editing.textView.isEditable = false
        editing.coordinator.cardControllers[0].rootView.onEdit()
        #expect(editing.textView.selectedRange == NSRange(location: 45, length: 0))
    }

    @Test("とても長い img の行も、カード 1 枚分の高さに収まる")
    func longHTMLLineDoesNotWrap() {
        let editing = Editing(
            markdown: "<img alt=\"写真\" src=\"" + String(repeating: "A", count: 50_000) + "\">\n朝",
            caretLocation: 50_023
        )
        #expect(editing.textView.caretRect(for: editing.textView.endOfDocument).minY < 200)
    }

    @Test("CRLF と CR の入った文字を入れると、LF にそろう")
    func carriageReturnsAreNormalized() {
        let editing = Editing(markdown: "", caretLocation: 0)
        #expect(
            !editing.coordinator.textView(
                editing.textView,
                shouldChangeTextIn: NSRange(location: 0, length: 0),
                replacementText: "朝\r\n昼\r夜"
            )
        )
        #expect(editing.textView.text == "朝\n昼\n夜")
        #expect(editing.source.markdown == "朝\n昼\n夜")
    }

    @Test("見出しの途中で改行すると、後半の行は見出しの書体でなくなる")
    func splittingHeadingRestylesBothLines() {
        let editing = Editing(markdown: "# 朝と夜", caretLocation: 3)
        #expect(editing.fontSize(location: 4) == 22)
        editing.textView.insertText("\n")
        #expect(editing.source.markdown == "# 朝\nと夜")
        #expect(editing.fontSize(location: 2) == 22)
        #expect(editing.fontSize(location: 4) == 15)
    }

    @Test("キャレットが別の行へ移ると、元の行の記法が隠れて移った先の記法が見える")
    func movingCaretSwitchesRevealedLine() {
        let editing = Editing(markdown: "# 朝\n# 夜", caretLocation: 0)
        #expect(!editing.isHidden(location: 0))
        #expect(editing.isHidden(location: 4))
        editing.textView.selectedRange = NSRange(location: 7, length: 0)
        editing.coordinator.textViewDidChangeSelection(editing.textView)
        #expect(editing.isHidden(location: 0))
        #expect(!editing.isHidden(location: 4))
    }

    @Test("文字の大きさを変えて引き直すと、段落の大きさが変わり見出しは変わらない")
    func changingBodyFontSizeRestylesParagraph() {
        let editing = Editing(markdown: "朝\n# 夜", caretLocation: 0)
        editing.coordinator.parent = EditorTextView(text: .constant(editing.source.markdown), bodyFontSize: 17)
        editing.coordinator.restyleAll()
        #expect(editing.fontSize(location: 0) == 17)
        #expect(editing.fontSize(location: 4) == 22)
        #expect(editing.coordinator.styledBodyFontSize == 17)
    }

    @Test("チェックリストが減ると、余ったチェックボックスは隠れる")
    func extraCheckboxesAreHidden() {
        let editing = Editing(markdown: "- [ ] 麦茶\n- [ ] 蚊取り線香\n朝", caretLocation: 21)
        #expect(editing.coordinator.checkboxViews.count == 2)
        #expect(editing.coordinator.checkboxViews.allSatisfy { !$0.isHidden })
        editing.textView.text = "朝"
        editing.coordinator.restyleAll()
        #expect(editing.coordinator.checkboxViews.allSatisfy { $0.isHidden })
    }

    @Test("チェックボックスは、項目名と完了の状態を読み上げに渡し、読み上げからも押せる")
    func checkboxIsAccessible() {
        let checkbox = EditorCheckboxOverlayView()
        checkbox.itemText = "麦茶"
        checkbox.done = true
        #expect(checkbox.isAccessibilityElement)
        #expect(checkbox.accessibilityLabel == "麦茶")
        #expect(checkbox.accessibilityTraits.contains([.toggleButton, .selected]))
        checkbox.done = false
        #expect(!checkbox.accessibilityTraits.contains(.selected))
        var toggleCount = 0
        checkbox.onToggle = { toggleCount += 1 }
        #expect(checkbox.accessibilityActivate())
        #expect(toggleCount == 1)
    }

    @Test("すべてコピーは、改行と空行を書いたとおりに残し、記法だけの行を含めない")
    func copyKeepsLineBreaks() {
        // 共有のペーストボードを読むと、OS がペーストの許可を求めてテストが止まることがあるため、専用のものを使う。
        let pasteboard = UIPasteboard.withUniqueName()
        editorCopyDraftToPasteboard(draftMarkdown: "# 朝\n昼\n\n\n夜\n- [ ] \n\n", pasteboard: pasteboard)
        #expect(pasteboard.string == "# 朝\n昼\n\n\n夜")
        #expect(pasteboard.contains(pasteboardTypes: ["public.rtf"]))
        UIPasteboard.remove(withName: pasteboard.name)
    }

    @Test("行の途中から選んだコピーと切り取りは、書式つきの方でも記号を落とさない")
    func selectionFromMiddleOfLineKeepsSymbols() throws {
        let editing = Editing(markdown: "タグ # 日記", caretLocation: 0)
        let pasteboard = UIPasteboard.withUniqueName()
        editing.textView.copyPasteboard = pasteboard
        for write in [editing.textView.copy(_:), editing.textView.cut(_:)] {
            pasteboard.items = []
            editing.textView.selectedRange = NSRange(location: 3, length: 4)
            write(nil)
            #expect(
                try NSAttributedString(
                    data: #require(pasteboard.data(forPasteboardType: "public.rtf")),
                    options: [.documentType: NSAttributedString.DocumentType.rtf],
                    documentAttributes: nil
                ).string == "# 日記"
            )
        }
        UIPasteboard.remove(withName: pasteboard.name)
    }

    @Test("見出しの単語を切り取っても、記法の空白は消えない")
    func cuttingWordKeepsSyntaxSpace() throws {
        let source = Editing.Source(markdown: "## 夕方から")
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 375, height: 600))
        window.rootViewController = UIHostingController(
            rootView: EditorTextView(text: Binding(get: { source.markdown }, set: { source.markdown = $0 }), bodyFontSize: 15)
        )
        window.makeKeyAndVisible()
        window.layoutIfNeeded()
        let textView = try #require(editorTextView(rootView: window))
        let pasteboard = UIPasteboard.withUniqueName()
        textView.copyPasteboard = pasteboard
        #expect(textView.smartInsertDeleteType == .no)
        textView.selectedRange = NSRange(location: 3, length: 2)
        textView.cut(nil)
        #expect(source.markdown == "## から")
        UIPasteboard.remove(withName: pasteboard.name)
        window.isHidden = true
    }

    @Test("空白や改行だけを選んだコピーは、書式つきの中身が空になるため、テキストだけを書き込む")
    func blankSelectionCopyWritesTextOnly() {
        let editing = Editing(markdown: "朝\n\n昼", caretLocation: 0)
        let pasteboard = UIPasteboard.withUniqueName()
        editing.textView.copyPasteboard = pasteboard
        editing.textView.selectedRange = NSRange(location: 1, length: 2)
        editing.textView.copy(nil)
        #expect(pasteboard.string == "\n\n")
        #expect(!pasteboard.contains(pasteboardTypes: ["public.rtf"]))
        UIPasteboard.remove(withName: pasteboard.name)
    }

    @Test("書き込み先を決めていないテキストビューは、共有のペーストボードにコピーする")
    func selectionCopyWritesToGeneralPasteboard() {
        let editing = Editing(markdown: "# 朝", caretLocation: 0)
        editing.textView.selectedRange = NSRange(location: 0, length: 3)
        let changeCount = UIPasteboard.general.changeCount
        editing.textView.copy(nil)
        // 中身を読むと OS がペーストの許可を求めることがあるため、変わった回数だけを見る。
        #expect(UIPasteboard.general.changeCount > changeCount)
    }

    @Test("選択範囲のコピーと切り取りは、記法の付いたテキストとリッチテキストの両方を書き込む。選択が無い時は書き込まない")
    func selectionCopyWritesTextAndRichText() throws {
        let editing = Editing(markdown: "# 朝\n- [ ] 麦茶\n夜", caretLocation: 0)
        let pasteboard = UIPasteboard.withUniqueName()
        editing.textView.copyPasteboard = pasteboard
        editing.textView.copy(nil)
        editing.textView.cut(nil)
        #expect(pasteboard.items.isEmpty)
        #expect(editing.source.markdown == "# 朝\n- [ ] 麦茶\n夜")
        editing.textView.selectedRange = NSRange(location: 0, length: 3)
        editing.textView.copy(nil)
        #expect(pasteboard.string == "# 朝")
        #expect(
            try NSAttributedString(
                data: #require(pasteboard.data(forPasteboardType: "public.rtf")),
                options: [.documentType: NSAttributedString.DocumentType.rtf],
                documentAttributes: nil
            ).string == "朝"
        )
        #expect(editing.source.markdown == "# 朝\n- [ ] 麦茶\n夜")
        editing.textView.selectedRange = NSRange(location: 4, length: 9)
        editing.textView.cut(nil)
        #expect(pasteboard.string == "- [ ] 麦茶\n")
        #expect(pasteboard.contains(pasteboardTypes: ["public.rtf"]))
        #expect(editing.source.markdown == "# 朝\n夜")
        UIPasteboard.remove(withName: pasteboard.name)
    }

    @Test("長い本文でも、1文字の入力から配置が終わるまでの平均が待たせない")
    func typingInLongEntryStaysResponsive() {
        let editing = Editing(
            markdown: (0..<300).map { "段落 \($0)\n- [ ] 項目 \($0)" }.joined(separator: "\n"),
            caretLocation: 0
        )
        let window = hostingWindow(editing: editing)
        let duration = ContinuousClock().measure {
            for _ in 0..<10 {
                editing.textView.insertText("あ")
                editing.textView.layoutIfNeeded()
            }
        }
        print("LONG_ENTRY_TYPING per keystroke: \(duration / 10)")
        #expect(editing.source.markdown.hasPrefix(String(repeating: "あ", count: 10)))
        // 1文字あたり 100 ミリ秒 (押した直後と感じられる応答の目安) を上限にする。
        #expect(duration / 10 < .milliseconds(100))
        window.isHidden = true
    }
}
#elseif canImport(AppKit)
import AppKit

/// macOS のテキストビューの編集が本文に反映されることと、チェックボックスを読み上げの要素として公開することを検証する。
@MainActor
struct EditorTextViewTests {
    @Test("チェックボックスの切り替えと CRLF の貼り付けが本文に入り、ロック中は切り替わらない")
    func editsReachSource() {
        var markdown = "- [ ] 麦茶\n"
        let coordinator = EditorTextView.Coordinator(
            parent: EditorTextView(text: Binding(get: { markdown }, set: { markdown = $0 }), bodyFontSize: 15)
        )
        let textView = EditorNSTextView(usingTextLayoutManager: true)
        textView.string = markdown
        textView.delegate = coordinator
        coordinator.textView = textView

        coordinator.toggleChecklistItem(syntaxRange: NSRange(location: 0, length: 6))
        #expect(markdown == "- [x] 麦茶\n")
        #expect(
            !coordinator.textView(textView, shouldChangeTextIn: NSRange(location: 9, length: 0), replacementString: "朝\r\n昼\r夜")
        )
        #expect(markdown == "- [x] 麦茶\n朝\n昼\n夜")

        textView.isEditable = false
        coordinator.toggleChecklistItem(syntaxRange: NSRange(location: 0, length: 6))
        #expect(markdown == "- [x] 麦茶\n朝\n昼\n夜")
    }

    @Test("Return での継続とリストの終わり、ショートカットの切り替えが本文に入る。変換中とロック中は切り替わらない")
    func checklistInputReachesSource() {
        var markdown = "- [x] 麦茶"
        let coordinator = EditorTextView.Coordinator(
            parent: EditorTextView(text: Binding(get: { markdown }, set: { markdown = $0 }), bodyFontSize: 15)
        )
        let textView = EditorNSTextView(usingTextLayoutManager: true)
        textView.string = markdown
        textView.delegate = coordinator
        coordinator.textView = textView
        textView.onReturn = { [weak coordinator] in
            coordinator?.continueChecklist() ?? false
        }

        textView.setSelectedRange(NSRange(location: 8, length: 0))
        textView.insertNewline(nil)
        #expect(markdown == "- [x] 麦茶\n- [ ] ")
        #expect(textView.selectedRange() == NSRange(location: 15, length: 0))
        textView.insertNewline(nil)
        #expect(markdown == "- [x] 麦茶\n")

        coordinator.toggleSelectedLines()
        #expect(markdown == "- [x] 麦茶\n- [ ] ")
        textView.isEditable = false
        coordinator.toggleSelectedLines()
        #expect(markdown == "- [x] 麦茶\n- [ ] ")
        textView.isEditable = true
        textView.setMarkedText(
            "さくら",
            selectedRange: NSRange(location: 3, length: 0),
            replacementRange: NSRange(location: 15, length: 0)
        )
        #expect(!coordinator.continueChecklist())
        coordinator.toggleSelectedLines()
        #expect(markdown == "- [x] 麦茶\n- [ ] さくら")
    }

    @Test("改行だけを貼り付けても、項目を続けない")
    func pastedNewlineDoesNotContinueChecklist() {
        let coordinator = EditorTextView.Coordinator(parent: EditorTextView(text: .constant("- [ ] 麦茶"), bodyFontSize: 15))
        let textView = EditorNSTextView(usingTextLayoutManager: true)
        textView.string = "- [ ] 麦茶"
        textView.delegate = coordinator
        coordinator.textView = textView
        textView.onReturn = { [weak coordinator] in
            coordinator?.continueChecklist() ?? false
        }
        textView.setSelectedRange(NSRange(location: 8, length: 0))
        let pasteboard = NSPasteboard.withUniqueName()
        pasteboard.setString("\n", forType: .string)
        #expect(textView.readSelection(from: pasteboard, type: .string))
        #expect(textView.string == "- [ ] 麦茶\n")
        pasteboard.releaseGlobally()
    }

    @Test("画面に載せたエディタで、Return が項目を続け、ショートカットがチェックボックスを切り替える")
    func hostedEditorHandlesReturnAndShortcut() throws {
        var markdown = "- [ ] 麦茶"
        let hostingView = NSHostingView(
            rootView: EditorTextView(text: Binding(get: { markdown }, set: { markdown = $0 }), bodyFontSize: 15)
        )
        hostingView.frame = NSRect(x: 0, y: 0, width: 375, height: 600)
        let window = NSWindow(contentRect: hostingView.frame, styleMask: [.titled], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.contentView = hostingView
        hostingView.layoutSubtreeIfNeeded()
        let textView = try #require(editorTextView(rootView: hostingView))
        // 単語を消す時に、記法の空白まで消える範囲へ広げない。
        #expect(
            textView.smartDeleteRange(forProposedRange: NSRange(location: 6, length: 2)) == NSRange(location: 6, length: 2)
        )
        textView.setSelectedRange(NSRange(location: 8, length: 0))
        textView.insertNewline(nil)
        #expect(markdown == "- [ ] 麦茶\n- [ ] ")
        textView.onChecklistToggle?()
        #expect(markdown == "- [ ] 麦茶\n- [x] ")
    }

    @Test("紙の色が変わると、カードの地の色も変わる")
    func cardFollowsPaperColor() throws {
        let editor = EditorTextView(text: .constant("<img alt=\"夕焼け\">\n朝"), bodyFontSize: 15)
        let hostingView = NSHostingView(rootView: editor.environment(\.paperColor, .red))
        hostingView.frame = NSRect(x: 0, y: 0, width: 375, height: 600)
        let window = NSWindow(contentRect: hostingView.frame, styleMask: [.titled], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.contentView = hostingView
        hostingView.layoutSubtreeIfNeeded()
        // SwiftUI の更新と、大きさの変化の後の並べ直しは次の runloop で届く。
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.5))
        let coordinator = try #require(editorTextView(rootView: hostingView)?.delegate as? EditorTextView.Coordinator)
        #expect(coordinator.cardViews.map(\.rootView.paperColor) == [.red])
        hostingView.rootView = editor.environment(\.paperColor, .blue)
        // SwiftUI の更新は、次の配置で届く。
        hostingView.needsLayout = true
        hostingView.layoutSubtreeIfNeeded()
        #expect(coordinator.cardViews.map(\.rootView.paperColor) == [.blue])
    }

    @Test("画面の外のカードから HTML の編集に移ると、キャレットの行が見える位置に来る")
    func editingFromCardRevealsCaret() throws {
        let hostingView = NSHostingView(
            rootView: EditorTextView(
                text: .constant((0..<60).map { "段落 \($0)\n" }.joined() + "<img alt=\"写真\">\n朝"),
                bodyFontSize: 15
            )
        )
        hostingView.frame = NSRect(x: 0, y: 0, width: 375, height: 600)
        let window = NSWindow(contentRect: hostingView.frame, styleMask: [.titled], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.contentView = hostingView
        hostingView.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.5))
        let textView = try #require(editorTextView(rootView: hostingView))
        textView.setSelectedRange(NSRange(location: 0, length: 0))
        textView.scrollToBeginningOfDocument(nil)
        let coordinator = try #require(textView.delegate as? EditorTextView.Coordinator)
        coordinator.updateCards()
        #expect(!textView.visibleRect.intersects(coordinator.cardViews[0].frame))
        coordinator.cardViews[0].rootView.onEdit()
        #expect(
            textView.textLayoutManager
                .flatMap { editorLineFrame(textLayoutManager: $0, location: textView.selectedRange().location - 1) }
                .map {
                    textView.visibleRect.intersects(
                        $0.offsetBy(dx: textView.textContainerOrigin.x, dy: textView.textContainerOrigin.y)
                    )
                } == true
        )
    }

    /// rootView の下にあるエディタのテキストビュー。無い時は nil を返す。
    private func editorTextView(rootView: NSView) -> EditorNSTextView? {
        rootView as? EditorNSTextView ?? rootView.subviews.lazy.compactMap { editorTextView(rootView: $0) }.first
    }

    @Test(
        "フォーカスがある時の ⌘Return・⌘L・⌘テンキーの Enter だけが、チェックボックスの切り替えを知らせる",
        arguments: [
            ("\r", 36, [.command], true, 1),
            ("\u{3}", 76, [.command], true, 1),
            ("l", 37, [.command], true, 1),
            ("l", 37, [.command, .shift], true, 0),
            ("l", 37, [], true, 0),
            ("k", 40, [.command], true, 0),
            ("l", 37, [.command], false, 0),
        ] as [(String, UInt16, NSEvent.ModifierFlags, Bool, Int)]
    )
    func shortcutsRequestToggle(
        characters: String,
        keyCode: UInt16,
        modifierFlags: NSEvent.ModifierFlags,
        isFocused: Bool,
        expectedToggleCount: Int
    ) throws {
        let textView = EditorNSTextView(usingTextLayoutManager: true)
        var toggleCount = 0
        textView.onChecklistToggle = { toggleCount += 1 }
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 375, height: 600),
            styleMask: [.titled],
            backing: .buffered,
            defer: true
        )
        window.isReleasedWhenClosed = false
        window.contentView?.addSubview(textView)
        window.makeFirstResponder(isFocused ? textView : nil)
        _ = textView.performKeyEquivalent(
            with: try #require(
                NSEvent.keyEvent(
                    with: .keyDown,
                    location: .zero,
                    modifierFlags: modifierFlags,
                    timestamp: 0,
                    windowNumber: window.windowNumber,
                    context: nil,
                    characters: characters,
                    charactersIgnoringModifiers: characters,
                    isARepeat: false,
                    keyCode: keyCode
                )
            )
        )
        #expect(toggleCount == expectedToggleCount)
    }

    @Test("画像と折りたたみの行はカードになり、行の順に重ならずに並ぶ。折りたたみの開閉は本文に入る")
    func cardsAreShownAndToggle() throws {
        var markdown = "<img alt=\"夕焼け\">\n<details><summary>メモ</summary></details>\n朝"
        let coordinator = EditorTextView.Coordinator(
            parent: EditorTextView(text: Binding(get: { markdown }, set: { markdown = $0 }), bodyFontSize: 15)
        )
        let textView = EditorNSTextView(usingTextLayoutManager: true)
        textView.frame = NSRect(x: 0, y: 0, width: 375, height: 600)
        textView.string = markdown
        textView.delegate = coordinator
        coordinator.textView = textView
        textView.setSelectedRange(NSRange(location: (markdown as NSString).length, length: 0))
        coordinator.restyleAll()

        #expect(coordinator.cardViews.filter { !$0.isHidden }.count == 2)
        #expect(coordinator.cardViews[0].frame.maxY <= coordinator.cardViews[1].frame.minY)
        #expect((textView.accessibilityChildren() ?? []).compactMap { $0 as? NSView }.contains(coordinator.cardViews[1]))
        coordinator.toggleDetails(
            card: try #require(editorHTMLCards(text: markdown as NSString, selectedRange: textView.selectedRange()).last)
        )
        #expect(markdown == "<img alt=\"夕焼け\">\n<details open><summary>メモ</summary></details>\n朝")
    }

    @Test("カードの行を消すと、残ったカードの操作は残った行に効く。変換中は変わらない")
    func remainingCardActsOnItsOwnLine() {
        var markdown = "<img alt=\"夕焼け\">\n<details><summary>メモ</summary></details>\n朝"
        let coordinator = EditorTextView.Coordinator(
            parent: EditorTextView(text: Binding(get: { markdown }, set: { markdown = $0 }), bodyFontSize: 15)
        )
        let textView = EditorNSTextView(usingTextLayoutManager: true)
        textView.frame = NSRect(x: 0, y: 0, width: 375, height: 600)
        textView.string = markdown
        textView.delegate = coordinator
        coordinator.textView = textView
        textView.setSelectedRange(NSRange(location: 58, length: 0))
        coordinator.restyleAll()
        textView.setSelectedRange(NSRange(location: 0, length: 16))
        textView.deleteBackward(nil)
        textView.setSelectedRange(NSRange(location: 42, length: 0))
        #expect(coordinator.cardViews.map(\.isHidden) == [false, true])
        textView.setMarkedText(
            "さくら",
            selectedRange: NSRange(location: 3, length: 0),
            replacementRange: NSRange(location: NSNotFound, length: 0)
        )
        coordinator.cardViews[0].rootView.onToggle()
        coordinator.cardViews[0].rootView.onEdit()
        #expect(textView.string == "<details><summary>メモ</summary></details>\n朝さくら")
        #expect(textView.selectedRange() == NSRange(location: 45, length: 0))
        textView.unmarkText()
        coordinator.cardViews[0].rootView.onToggle()
        #expect(markdown == "<details open><summary>メモ</summary></details>\n朝さくら")
        coordinator.cardViews[0].rootView.onEdit()
        #expect(textView.selectedRange() == NSRange(location: 45, length: 0))
        #expect(coordinator.cardViews.map(\.isHidden) == [true, true])
        textView.setSelectedRange(NSRange(location: 47, length: 0))
        textView.isEditable = false
        coordinator.cardViews[0].rootView.onToggle()
        coordinator.cardViews[0].rootView.onEdit()
        #expect(markdown == "<details open><summary>メモ</summary></details>\n朝さくら")
        #expect(textView.selectedRange() == NSRange(location: 47, length: 0))
    }

    @Test("Return での継続と切り替えを、取り消しとやり直しで行き来できる")
    func checklistEditsAreUndoable() {
        var markdown = "- [ ] 麦茶"
        let coordinator = EditorTextView.Coordinator(
            parent: EditorTextView(text: Binding(get: { markdown }, set: { markdown = $0 }), bodyFontSize: 15)
        )
        let textView = EditorNSTextView(usingTextLayoutManager: true)
        textView.allowsUndo = true
        textView.string = markdown
        textView.delegate = coordinator
        coordinator.textView = textView
        // テストでは runloop ごとの自動の区切りが働かないため、編集ごとに区切る。
        coordinator.undoManager.groupsByEvent = false
        textView.setSelectedRange(NSRange(location: 8, length: 0))
        for edit in [{ _ = coordinator.continueChecklist() }, { coordinator.toggleSelectedLines() }] {
            coordinator.undoManager.beginUndoGrouping()
            edit()
            textView.breakUndoCoalescing()
            coordinator.undoManager.endUndoGrouping()
        }
        #expect(markdown == "- [ ] 麦茶\n- [x] ")
        coordinator.undoManager.undo()
        #expect(markdown == "- [ ] 麦茶\n- [ ] ")
        coordinator.undoManager.undo()
        #expect(markdown == "- [ ] 麦茶")
        coordinator.undoManager.redo()
        #expect(markdown == "- [ ] 麦茶\n- [ ] ")
    }

    @Test("変換中の文字も本文に入り、変換が確定しても変わらない")
    func markedTextReachesSource() {
        var markdown = "朝"
        let coordinator = EditorTextView.Coordinator(
            parent: EditorTextView(text: Binding(get: { markdown }, set: { markdown = $0 }), bodyFontSize: 15)
        )
        let textView = EditorNSTextView(usingTextLayoutManager: true)
        textView.string = markdown
        textView.delegate = coordinator
        coordinator.textView = textView
        textView.setMarkedText(
            "さくら",
            selectedRange: NSRange(location: 3, length: 0),
            replacementRange: NSRange(location: 1, length: 0)
        )
        #expect(textView.hasMarkedText())
        #expect(markdown == "朝さくら")
        textView.viewWillMove(toWindow: nil)
        #expect(textView.string == "朝さくら")
        #expect(markdown == "朝さくら")
    }

    @Test("変換中の文字は、テキストビューが window から外れる前に確定する")
    func markedTextIsCommittedBeforeLeavingWindow() {
        let textView = EditorNSTextView(usingTextLayoutManager: true)
        textView.string = "朝"
        textView.setMarkedText(
            "へんか",
            selectedRange: NSRange(location: 3, length: 0),
            replacementRange: NSRange(location: 1, length: 0)
        )
        #expect(textView.hasMarkedText())
        textView.viewWillMove(toWindow: nil)
        #expect(!textView.hasMarkedText())
        #expect(textView.string == "朝へんか")
    }

    @Test("画面の外の行にも、チェックボックスが行の順に並ぶ")
    func checkboxesArePlacedOutsideVisibleArea() {
        let coordinator = EditorTextView.Coordinator(parent: EditorTextView(text: .constant(""), bodyFontSize: 15))
        let textView = EditorNSTextView(usingTextLayoutManager: true)
        textView.frame = NSRect(x: 0, y: 0, width: 375, height: 600)
        textView.string = (0..<150).map { "段落 \($0)\n- [ ] 項目 \($0)\n" }.joined()
        textView.delegate = coordinator
        coordinator.textView = textView
        textView.setSelectedRange(NSRange(location: 0, length: 0))
        coordinator.restyleAll()

        #expect(coordinator.checkboxViews.count == 150)
        #expect(coordinator.checkboxViews.allSatisfy { !$0.isHidden && $0.frame.width > 0 })
        #expect(zip(coordinator.checkboxViews, coordinator.checkboxViews.dropFirst()).allSatisfy { $0.frame.maxY <= $1.frame.minY })
    }

    @Test("すべてコピーは、改行と空行を書いたとおりに残したテキストとリッチテキストの両方を書き込む")
    func copyDraftWritesTextAndRichText() {
        let pasteboard = NSPasteboard.withUniqueName()
        editorCopyDraftToPasteboard(draftMarkdown: "# 朝\n昼\n\n\n夜\n- [ ] \n\n", pasteboard: pasteboard)
        #expect(pasteboard.string(forType: .string) == "# 朝\n昼\n\n\n夜")
        #expect(pasteboard.data(forType: .rtf) != nil)
        pasteboard.releaseGlobally()
    }

    @Test("本文の末尾へキャレットを置いてフォーカスする。ロック中はしない", arguments: [true, false])
    func startEditingAtEndFocusesOnlyWhenEditable(isEditable: Bool) {
        let coordinator = EditorTextView.Coordinator(parent: EditorTextView(text: .constant("朝\n昼"), bodyFontSize: 15))
        let textView = EditorNSTextView(usingTextLayoutManager: true)
        textView.string = "朝\n昼"
        textView.setSelectedRange(NSRange(location: 0, length: 0))
        textView.isEditable = isEditable
        coordinator.textView = textView
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 375, height: 600),
            styleMask: [.titled],
            backing: .buffered,
            defer: true
        )
        window.isReleasedWhenClosed = false
        window.contentView?.addSubview(textView)
        coordinator.startEditingAtEnd()
        #expect((window.firstResponder === textView) == isEditable)
        #expect(textView.selectedRange() == NSRange(location: isEditable ? 3 : 0, length: 0))
    }

    @Test("選択範囲のコピーは、記法の付いたテキストと、記法を出さないリッチテキストの両方を書き出す")
    func selectionCopyWritesTextAndRichText() throws {
        let textView = EditorNSTextView(usingTextLayoutManager: true)
        textView.isRichText = true
        textView.string = "# 朝\n昼"
        textView.setSelectedRange(NSRange(location: 0, length: 3))
        let pasteboard = NSPasteboard.withUniqueName()
        #expect(textView.writeSelection(to: pasteboard, types: textView.writablePasteboardTypes))
        #expect(pasteboard.string(forType: .string) == "# 朝")
        let richText = try NSAttributedString(
            data: #require(pasteboard.data(forType: .rtf)),
            options: [.documentType: NSAttributedString.DocumentType.rtf],
            documentAttributes: nil
        )
        #expect(richText.string == "朝")
        #expect(richText.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor != .clear)

        // 選択が無い時は、ペーストボードに今ある内容を消さない。
        textView.setSelectedRange(NSRange(location: 0, length: 0))
        #expect(!textView.writeSelection(to: pasteboard, types: textView.writablePasteboardTypes))
        #expect(pasteboard.string(forType: .string) == "# 朝")
        pasteboard.releaseGlobally()
    }

    @Test("離れた範囲を選んだコピーは、すべての範囲を書き出し、行の途中から選んだ記号も落とさない")
    func multipleSelectionCopyWritesAllRanges() throws {
        let textView = EditorNSTextView(usingTextLayoutManager: true)
        textView.isRichText = true
        textView.string = "# 朝\nタグ # 日記"
        textView.setSelectedRanges(
            [NSValue(range: NSRange(location: 0, length: 3)), NSValue(range: NSRange(location: 7, length: 4))],
            affinity: .downstream,
            stillSelecting: false
        )
        let pasteboard = NSPasteboard.withUniqueName()
        #expect(textView.writeSelection(to: pasteboard, types: textView.writablePasteboardTypes))
        #expect(pasteboard.string(forType: .string) == "# 朝\n# 日記")
        #expect(
            try NSAttributedString(
                data: #require(pasteboard.data(forType: .rtf)),
                options: [.documentType: NSAttributedString.DocumentType.rtf],
                documentAttributes: nil
            ).string == "朝\n# 日記"
        )
        pasteboard.releaseGlobally()
    }

    @Test("改行だけを選んだコピーは、書式つきの中身が空になるため、テキストだけを書き出す")
    func blankSelectionCopyWritesTextOnly() {
        let textView = EditorNSTextView(usingTextLayoutManager: true)
        textView.isRichText = true
        textView.string = "朝\n\n昼"
        textView.setSelectedRange(NSRange(location: 1, length: 2))
        let pasteboard = NSPasteboard.withUniqueName()
        #expect(textView.writeSelection(to: pasteboard, types: textView.writablePasteboardTypes))
        #expect(pasteboard.string(forType: .string) == "\n\n")
        #expect(pasteboard.data(forType: .rtf) == nil)
        pasteboard.releaseGlobally()
    }

    @Test("両方の形式を持つ内容をドラッグで落としても、記法の付いたテキストが入る")
    func droppedContentKeepsMarkdown() {
        let textView = EditorNSTextView(usingTextLayoutManager: true)
        textView.isRichText = true
        textView.frame = NSRect(x: 0, y: 0, width: 300, height: 300)
        let window = NSWindow(contentRect: textView.frame, styleMask: [.titled], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.contentView?.addSubview(textView)
        let pasteboard = NSPasteboard.withUniqueName()
        editorCopyDraftToPasteboard(draftMarkdown: "- [ ] 麦茶", pasteboard: pasteboard)
        let draggingInfo = StubDraggingInfo(draggingPasteboard: pasteboard, draggingDestinationWindow: window)
        _ = textView.draggingEntered(draggingInfo)
        _ = textView.draggingUpdated(draggingInfo)
        #expect(textView.prepareForDragOperation(draggingInfo))
        #expect(textView.performDragOperation(draggingInfo))
        #expect(textView.string == "- [ ] 麦茶")
        pasteboard.releaseGlobally()
    }

    @Test("HTML とテキストを持つ内容はテキストで読み、リッチテキストだけの内容はそのまま読む")
    func richContentIsReadAsTextOnlyWhenTextExists() {
        let textView = EditorNSTextView(usingTextLayoutManager: true)
        textView.isRichText = true
        let pasteboard = NSPasteboard.withUniqueName()
        pasteboard.clearContents()
        pasteboard.setString("<h1>朝</h1>", forType: .html)
        pasteboard.setString("# 朝", forType: .string)
        #expect(textView.readSelection(from: pasteboard))
        #expect(textView.string == "# 朝")

        textView.string = ""
        pasteboard.clearContents()
        pasteboard.setData(Data("{\\rtf1 abc}".utf8), forType: .rtf)
        #expect(textView.readSelection(from: pasteboard))
        #expect(textView.string == "abc")
        pasteboard.releaseGlobally()
    }

    @Test("ファイルとテキストを持つ内容では、標準が選ぶ形式を変えない")
    func fileContentKeepsStandardType() {
        let textView = EditorNSTextView(usingTextLayoutManager: true)
        textView.isRichText = true
        let standardTextView = NSTextView(usingTextLayoutManager: true)
        standardTextView.isRichText = true
        let pasteboard = NSPasteboard.withUniqueName()
        pasteboard.clearContents()
        pasteboard.writeObjects([URL(fileURLWithPath: "/tmp/a.txt") as NSURL])
        pasteboard.setString("a.txt", forType: .string)
        #expect(
            textView.preferredPasteboardType(from: pasteboard.types ?? [], restrictedToTypesFrom: textView.acceptableDragTypes)
                == standardTextView.preferredPasteboardType(
                    from: pasteboard.types ?? [],
                    restrictedToTypesFrom: standardTextView.acceptableDragTypes
                )
        )
        pasteboard.releaseGlobally()
    }

    /// テキストビューの左上に落とすドラッグ。ほかのアプリから来た (元のビューが無い) ものとして振る舞う。
    private final class StubDraggingInfo: NSObject, NSDraggingInfo {
        /// 落とす内容の入ったペーストボード。
        let draggingPasteboard: NSPasteboard
        /// 落とす先のテキストビューがある window。
        let draggingDestinationWindow: NSWindow?
        /// ドラッグ元が許す操作。テキストのドラッグ元が普通に許すものをすべて許し、操作の種類で断られないようにする。
        let draggingSourceOperationMask: NSDragOperation = [.copy, .move, .generic]
        /// 落とす位置 (window の座標)。
        let draggingLocation = NSPoint(x: 5, y: 290)
        /// ドラッグ中の画像の位置。落とす位置と同じにする。
        let draggedImageLocation = NSPoint(x: 5, y: 290)
        /// ドラッグ中の画像。使わないため無し。
        let draggedImage: NSImage? = nil
        /// ドラッグ元のビュー。ほかのアプリから来たものとするため無し。
        let draggingSource: Any? = nil
        /// ドラッグごとの番号。1 回しか落とさないため固定。
        let draggingSequenceNumber = 1
        /// スプリングローディングの強調。使わない。
        let springLoadingHighlight = NSSpringLoadingHighlight.none
        /// 複数の項目の並べ方。項目は 1 つのため無し。
        var draggingFormation = NSDraggingFormation.none
        /// 落とした先へ画像を動かすか。使わない。
        var animatesToDestination = false
        /// 落とせる項目の数。落とす内容は 1 つのため 1。
        var numberOfValidItemsForDrop = 1

        /// 落とす内容と、落とす先の window を受け取る。
        init(draggingPasteboard: NSPasteboard, draggingDestinationWindow: NSWindow) {
            self.draggingPasteboard = draggingPasteboard
            self.draggingDestinationWindow = draggingDestinationWindow
        }

        /// 画像を戻すアニメーション。画像が無いため何もしない。
        func slideDraggedImage(to screenPoint: NSPoint) {}

        /// スプリングローディングの取り消し。使わないため何もしない。
        func resetSpringLoading() {}

        /// ドラッグ中の項目の列挙。画像の差し替えにだけ使われるため何もしない。
        func enumerateDraggingItems(
            options enumOpts: NSDraggingItemEnumerationOptions,
            for view: NSView?,
            classes classArray: [AnyClass],
            searchOptions: [NSPasteboard.ReadingOptionKey: Any],
            using block: (NSDraggingItem, Int, UnsafeMutablePointer<ObjCBool>) -> Void
        ) {}
    }

    @Test("表示中のチェックボックスだけが、項目名と完了の状態を持つ子要素になり、読み上げからも押せる")
    func visibleCheckboxesAreAccessibilityChildren() throws {
        let textView = EditorNSTextView(frame: NSRect(x: 0, y: 0, width: 375, height: 600))
        let checkbox = EditorCheckboxOverlayView()
        checkbox.itemText = "麦茶"
        checkbox.done = true
        var toggleCount = 0
        checkbox.onToggle = { toggleCount += 1 }
        textView.addSubview(checkbox)
        let hiddenCheckbox = EditorCheckboxOverlayView()
        hiddenCheckbox.isHidden = true
        textView.addSubview(hiddenCheckbox)
        let otherView = NSView()
        textView.addSubview(otherView)

        let children = (textView.accessibilityChildren() ?? []).compactMap { $0 as? NSView }
        #expect(children.contains(checkbox))
        #expect(!children.contains(hiddenCheckbox))
        #expect(!children.contains(otherView))
        let child = try #require(children.first { $0 == checkbox })
        #expect(child.accessibilityRole() == .checkBox)
        #expect(child.accessibilityLabel() == "麦茶")
        #expect(child.accessibilityValue() as? Int == 1)
        #expect(child.accessibilityPerformPress())
        #expect(toggleCount == 1)
    }
}
#endif
