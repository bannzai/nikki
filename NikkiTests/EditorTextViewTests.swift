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

            // クラスには memberwise initializer が無いため書く。
            init(markdown: String) {
                self.markdown = markdown
            }
        }

        // テキストビューと Coordinator を互いに結ぶ処理が要るため、memberwise ではなくカスタム init にする。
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

    @Test("チェックリスト行の Return は次の項目を続け、空の項目の Return は記法を消す")
    func returnContinuesAndEndsChecklist() {
        let editing = Editing(markdown: "- [x] 麦茶", caretLocation: 8)
        #expect(
            !editing.coordinator.textView(
                editing.textView,
                shouldChangeTextIn: NSRange(location: 8, length: 0),
                replacementText: "\n"
            )
        )
        #expect(editing.source.markdown == "- [x] 麦茶\n- [ ] ")
        #expect(editing.textView.selectedRange == NSRange(location: 15, length: 0))
        #expect(
            !editing.coordinator.textView(
                editing.textView,
                shouldChangeTextIn: NSRange(location: 15, length: 0),
                replacementText: "\n"
            )
        )
        #expect(editing.source.markdown == "- [x] 麦茶\n")
        #expect(editing.textView.selectedRange == NSRange(location: 9, length: 0))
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

    @Test("⌘Return と ⌘L のショートカットを持つ")
    func shortcutsAreRegistered() {
        #expect(
            Set(
                (EditorUITextView(usingTextLayoutManager: true).keyCommands ?? [])
                    .filter { $0.modifierFlags == .command }
                    .compactMap(\.input)
            )
            .isSuperset(of: ["\r", "l"])
        )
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

    @Test("画面に載せた後で見える範囲が広がると、新しく見えた行のチェックボックスとカードも、行の順に重ならずに出る")
    func overlaysFollowVisibleArea() {
        let editing = Editing(
            markdown: (0..<100).map { "段落 \($0)\n- [ ] 項目 \($0)\n<img alt=\"写真 \($0)\">\n" }.joined(),
            caretLocation: 0
        )
        editing.textView.onLayout = { editing.coordinator.placeOverlays() }
        // 画面に載せないと、OS が見える範囲だけを配置する動きにならない。
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 375, height: 900))
        window.rootViewController = UIViewController()
        window.rootViewController?.view.addSubview(editing.textView)
        window.isHidden = false
        // キーボードが出ている時と、閉じて見える範囲が広がった時の高さ。
        for height in [200, 900] as [CGFloat] {
            editing.textView.frame = CGRect(x: 0, y: 0, width: 375, height: height)
            editing.textView.layoutIfNeeded()
            let frames =
                (editing.coordinator.checkboxViews.filter { !$0.isHidden }.map(\.frame)
                + editing.coordinator.cardControllers.filter { !$0.view.isHidden }.map(\.view.frame))
                .sorted { $0.minY < $1.minY }
            // 1 組 (段落・項目・画像) の高さは 250 に満たないため、見える範囲の下端の近くまで並んでいるはず。
            #expect((frames.last?.maxY ?? 0) >= height - 250)
            #expect(zip(frames, frames.dropFirst()).allSatisfy { $0.maxY <= $1.minY })
        }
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

    @Test("長い本文を下端から上へスクロールしても、見えているチェックリスト行にチェックボックスが出て、位置が行とそろう")
    func checkboxesFollowLinesWhileScrollingUp() {
        // 折り返す段落を混ぜ、画面外の行の高さが概算とずれるようにする。
        let editing = Editing(
            markdown: (0..<100).map {
                String(repeating: "折り返す長い段落。", count: 6) + "\n- [ ] 項目 \($0)\n<img alt=\"写真 \($0)\">\n"
            }.joined(),
            caretLocation: 0
        )
        editing.textView.onLayout = { editing.coordinator.placeOverlays() }
        // 画面に載せないと、OS が見える範囲だけを配置する動きにならない。
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 375, height: 600))
        window.rootViewController = UIViewController()
        window.rootViewController?.view.addSubview(editing.textView)
        window.isHidden = false
        editing.textView.layoutIfNeeded()
        editing.textView.scrollRangeToVisible(NSRange(location: (editing.textView.text as NSString).length, length: 0))
        editing.textView.layoutIfNeeded()
        for _ in 0..<20 {
            editing.textView.contentOffset.y -= 300
            editing.textView.layoutIfNeeded()
            let visibleIndices = editing.coordinator.checkboxViews.indices.filter {
                !editing.coordinator.checkboxViews[$0].isHidden
                    && editing.textView.bounds.contains(editing.coordinator.checkboxViews[$0].frame)
            }
            // 1 組 (折り返す段落・項目・画像) の高さは画面の高さの半分ほどのため、必ず 1 つ以上の項目が見える。
            #expect(!visibleIndices.isEmpty)
            for index in visibleIndices {
                let frame = editing.coordinator.checkboxViews[index].frame
                let syntaxRange = editing.coordinator.boxes[index].syntaxRange
                // チェックボックスの中心にある文字が、その項目の記法になっている。
                #expect(
                    editing.textView.closestPosition(to: CGPoint(x: frame.midX, y: frame.midY)).map {
                        (syntaxRange.location...NSMaxRange(syntaxRange))
                            .contains(editing.textView.offset(from: editing.textView.beginningOfDocument, to: $0))
                    } == true
                )
            }
        }
        window.isHidden = true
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

    @Test("長い本文でも、1文字の入力で装飾の引き直しが入力を待たせない")
    func typingInLongEntryStaysResponsive() {
        let editing = Editing(
            markdown: (0..<300).map { "段落 \($0)\n- [ ] 項目 \($0)" }.joined(separator: "\n"),
            caretLocation: 0
        )
        let duration = ContinuousClock().measure {
            for _ in 0..<10 {
                editing.textView.insertText("あ")
            }
        }
        print("LONG_ENTRY_TYPING per keystroke: \(duration / 10)")
        #expect(editing.source.markdown.hasPrefix(String(repeating: "あ", count: 10)))
        // 1文字あたり 100 ミリ秒 (押した直後と感じられる応答の目安) を上限にする。
        #expect(duration / 10 < .milliseconds(100))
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

        textView.setSelectedRange(NSRange(location: 8, length: 0))
        textView.insertText("\n", replacementRange: NSRange(location: NSNotFound, length: 0))
        #expect(markdown == "- [x] 麦茶\n- [ ] ")
        #expect(textView.selectedRange() == NSRange(location: 15, length: 0))
        textView.insertText("\n", replacementRange: NSRange(location: NSNotFound, length: 0))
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
        coordinator.toggleSelectedLines()
        #expect(markdown == "- [x] 麦茶\n- [ ] さくら")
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

    @Test("選択範囲のコピーは、記法の付いたプレーンテキストだけを書き出す")
    func selectionCopyWritesPlainTextOnly() {
        let textView = EditorNSTextView(usingTextLayoutManager: true)
        textView.isRichText = true
        textView.string = "# 朝\n昼"
        textView.setSelectedRange(NSRange(location: 0, length: 3))
        let pasteboard = NSPasteboard.withUniqueName()
        #expect(textView.writeSelection(to: pasteboard, types: textView.writablePasteboardTypes))
        #expect(pasteboard.string(forType: .string) == "# 朝")
        #expect(pasteboard.data(forType: .rtf) == nil)

        // 選択が無い時は、ペーストボードに今ある内容を消さない。
        textView.setSelectedRange(NSRange(location: 0, length: 0))
        #expect(!textView.writeSelection(to: pasteboard, types: textView.writablePasteboardTypes))
        #expect(pasteboard.string(forType: .string) == "# 朝")
        pasteboard.releaseGlobally()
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
