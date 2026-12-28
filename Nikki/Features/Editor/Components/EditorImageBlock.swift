import SwiftUI

/// img プレースホルダ。45°ストライプ地 + mono ラベル。
struct EditorImageBlock: View {
    /// 枠の高さ。1 つのテキストビューに作り替える前 (issue #111) の見た目を保つための値。
    static let height: CGFloat = 150

    let label: String

    @Environment(\.paperColor) private var paperColor

    var body: some View {
        ZStack {
            EditorDiagonalStripes()
            Text("img: \(label)")
                .font(.inkMono(11))
                .foregroundStyle(Color.inkLabelGray)
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(paperColor.opacity(0.9))
                )
        }
        .frame(maxWidth: .infinity)
        .frame(height: Self.height)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

struct EditorImageBlock_Previews: PreviewProvider {
    static var previews: some View {
        EditorImageBlock(label: "夕焼けの写真")
            .padding()
            .background(Color.inkPaper)
    }
}
