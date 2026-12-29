import Foundation
import Testing

@testable import Nikki

#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif

/// コピーのリッチテキスト表現(editorCopyAttributedString)のテスト。
/// プレーンテキスト表現は渡した markdown そのもののため、書き込む側の EditorTextViewTests が受け持つ。
struct EditorBlockCopyTests {
    @Test(
        "行の途中から選んだ時は、選んだ文字が記法の形でも落とさない。行頭から選んだ行は書式を付ける",
        arguments: [
            ("タグ # 日記", 3, 4, "# 日記"),
            ("朝 - [ ] 麦茶\n# 昼", 2, 12, "- [ ] 麦茶\n昼"),
            ("朝\n# 昼", 1, 4, "昼"),
            ("# 朝", 0, 3, "朝"),
        ]
    )
    func selectionFromMiddleOfLineKeepsCharacters(text: String, location: Int, length: Int, expected: String) {
        #expect(
            editorCopyAttributedString(
                blocks: editorSelectionBlocks(
                    text: text as NSString,
                    selectedRange: NSRange(location: location, length: length)
                )
            ).string == expected
        )
    }

    @Test(
        "見出しは記法の # を出さず、レベルごとの大きさ・太さのシステムフォントになる",
        arguments: [("# 買ったもの", 22, true), ("## 買ったもの", 18, true), ("### 買ったもの", 16, false)]
    )
    func headingKeepsStyleWithoutSyntax(markdown: String, size: CGFloat, isBold: Bool) {
        let attributed = editorCopyAttributedString(blocks: Block.blocks(fromMarkdown: markdown))
        #expect(attributed.string == "買ったもの")
        #expect(
            attributed.attribute(.font, at: 0, effectiveRange: nil) as? EditorTextFont
                == .systemFont(ofSize: size, weight: isBold ? .bold : .medium)
        )
    }

    @Test("チェックリストは記法を出さず、チェックボックスの記号と完了の打ち消し線になる")
    func checklistKeepsStyleWithoutSyntax() {
        let attributed = editorCopyAttributedString(blocks: Block.blocks(fromMarkdown: "- [ ] 麦茶のパック\n- [x] 蚊取り線香"))
        #expect(attributed.string == "☐ 麦茶のパック\n☑ 蚊取り線香")
        let doneLocation = (attributed.string as NSString).range(of: "☑").location
        #expect(attributed.attribute(.strikethroughStyle, at: doneLocation, effectiveRange: nil) as? Int == NSUnderlineStyle.single.rawValue)
        #expect(attributed.attribute(.strikethroughStyle, at: 0, effectiveRange: nil) == nil)
    }

    @Test("複数ブロックは改行で区切られ、img・details は元の行のまま運ばれる")
    func joinsBlocksWithNewlines() {
        let attributed = editorCopyAttributedString(
            blocks: Block.blocks(fromMarkdown: "## 買ったもの\n\n蝉の声で目が覚めた。\n\n<img alt=\"夕焼けの写真\">")
        )
        #expect(attributed.string == "買ったもの\n蝉の声で目が覚めた。\n<img alt=\"夕焼けの写真\">")
    }
}
