import SwiftUI

/// 見出しブロック。
struct EditorHeadingBlock: View {
    let level: Int
    let text: String

    var body: some View {
        Text(text)
            .font(EditorHeadingFont.font(level: level))
            .foregroundStyle(Color.ink)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// 見出しレベルごとの書体。表示・編集・コピーの見出しは、どれもここの大きさと太さから書体を作る。
enum EditorHeadingFont {
    /// 見出しの文字の大きさ。設定「文字の大きさ」には連動しない。
    static func size(level: Int) -> CGFloat {
        switch level {
        case ...1: return 22
        case 2: return 18
        default: return 16
        }
    }

    /// 見出しの文字の太さ。
    static func weight(level: Int) -> InkFontWeight {
        switch level {
        case ...2: return .bold
        default: return .medium
        }
    }

    /// SwiftUI の表示に使う見出しの書体。
    static func font(level: Int) -> Font {
        .ink(size(level: level), weight(level: level))
    }
}

struct EditorHeadingBlock_Previews: PreviewProvider {
    static var previews: some View {
        EditorHeadingBlock(level: 2, text: "買ったもの")
            .padding()
            .background(Color.inkPaper)
    }
}
