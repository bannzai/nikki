import Foundation

/// チェックリスト1項目。Block と同じく表示用の値型で、SwiftData には保存されない。
struct ChecklistItem: Identifiable, Hashable {
    var id: UUID = UUID()
    var text: String
    var done: Bool
}

/// 日記本文を構成するブロック。マークダウン互換の見出し / 段落 / チェックリストと、
/// サポートする HTML タグ(img / details)を表現する。
///
/// 表示用の値型であり、SwiftData には保存されない。associated value 付きの enum は
/// SwiftData の @Model として型情報ごと永続化できないため、本文は
/// JournalEntry.bodyMarkdown(markdown 文字列)として保存し、表示時にこの型へパースして使う。
/// この type-safe な構造がないと、各 View が生の markdown 文字列を都度解釈することになり不便なため必要。
enum Block: Identifiable, Hashable {
    case heading(id: UUID = UUID(), level: Int, text: String)
    case paragraph(id: UUID = UUID(), text: String)
    case checklist(id: UUID = UUID(), items: [ChecklistItem])
    // img / details の rawMarkdown は本文にあった元の行そのもの。表示は label / summary で行い、
    // 書き戻しは rawMarkdown を使うことで、パースが解釈しない属性(src 等)や書き方を失わない。
    case image(id: UUID = UUID(), label: String, rawMarkdown: String)
    case details(id: UUID = UUID(), summary: String, isCollapsed: Bool, rawMarkdown: String)

    // 編集ヘルパー(下の「編集」セクション)が nonisolated な純粋関数からブロックを探せるようにする。
    nonisolated var id: UUID {
        switch self {
        case .heading(let id, _, _): return id
        case .paragraph(let id, _): return id
        case .checklist(let id, _): return id
        case .image(let id, _, _): return id
        case .details(let id, _, _, _): return id
        }
    }
}

// MARK: - markdown ⇔ [Block]

// 状態を持たない純粋関数のため nonisolated にし、nonisolated な @Model のプロパティからも呼べるようにする。
nonisolated extension Block {
    /// markdown 文字列を行単位で [Block] にパースする。
    /// サポートするのは見出し(#〜###)・チェックリスト(- [ ] / - [x])・img・details・段落のみで、
    /// どれにも当てはまらない行はそのまま段落として扱う。空行はブロックの区切りとして読み飛ばす。
    static func blocks(fromMarkdown markdown: String) -> [Block] {
        var blocks: [Block] = []
        // 連続するチェックリスト行を 1 つの checklist ブロックにまとめるためのバッファ。
        var checklistItems: [ChecklistItem] = []

        func flushChecklist() {
            if !checklistItems.isEmpty {
                blocks.append(.checklist(items: checklistItems))
                checklistItems = []
            }
        }

        for rawLine in markdown.components(separatedBy: .newlines) {
            if rawLine.trimmingCharacters(in: .whitespaces).isEmpty {
                flushChecklist()
                continue
            }
            // 記法の判定は行頭 (インデントなし) に限る。インデントされた「- [ ] 」等をブロックに
            // 変換すると、書き戻しでインデントが失われて元のテキストを壊すため、段落として raw のまま持つ。
            if let item = checklistItem(fromLine: rawLine) {
                checklistItems.append(item)
                continue
            }
            flushChecklist()
            if let heading = heading(fromLine: rawLine) {
                blocks.append(heading)
            } else if let image = image(rawLine: rawLine) {
                blocks.append(image)
            } else if let details = details(rawLine: rawLine) {
                blocks.append(details)
            } else {
                // 書き戻しで行内の空白まで元のまま残るよう、トリムせず元の行を持つ。
                blocks.append(.paragraph(text: rawLine))
            }
        }
        flushChecklist()
        return blocks
    }

    /// 入力欄に貼り付けなどで一度に入った複数行テキストを、markdown の記法を解釈してブロック列にする。
    /// blocks(fromMarkdown:) と違い、空行を読み飛ばさず空の段落として残す。入力欄の中では空行は
    /// ブロックの区切りではなく、Return の入力で続きを書く空の段落になる位置のため。
    static func blocks(fromPastedText text: String) -> [Block] {
        blocks(lines: editorLines(originalText: "", newText: text))
    }

    /// 入力欄の1行と、その行が今回の入力で新しく入った文字だけでできているか。
    /// 新しく入った行だけを markdown の記法として解釈し、元からあった行は文字のまま残すために使う。
    struct EditorLine {
        /// 行の文字(改行は含まない)。
        var text: String
        /// 今回の入力で新しく入った範囲に、この行が丸ごと収まるか。
        var isInserted: Bool
    }

    /// 入力欄のテキストの変化を行に分け、各行が新しく入った範囲に収まるかを付ける。
    /// 変化の前後で一致する部分(共通の接頭辞・接尾辞)は元からあった文字とみなす。
    /// Return を押しただけの入力や、既存の本文の途中・末尾への貼り付けで、
    /// 元からあった行が markdown として解釈されてブロックの種類や文字が変わるのを防ぐ(issue #100)。
    static func editorLines(originalText: String, newText: String) -> [EditorLine] {
        let original = Array(normalizingNewlines(text: originalText))
        let new = Array(normalizingNewlines(text: newText))
        var prefixCount = 0
        while prefixCount < original.count, prefixCount < new.count, original[prefixCount] == new[prefixCount] {
            prefixCount += 1
        }
        var suffixCount = 0
        while suffixCount < original.count - prefixCount, suffixCount < new.count - prefixCount,
            original[original.count - 1 - suffixCount] == new[new.count - 1 - suffixCount]
        {
            suffixCount += 1
        }
        let insertedRange = prefixCount..<(new.count - suffixCount)

        var lines: [EditorLine] = []
        var lineStart = 0
        // 最後の行も同じ処理で閉じられるよう、終端を改行と同じ区切りとして扱う。
        for index in 0...new.count {
            if index == new.count || new[index] == "\n" {
                lines.append(
                    EditorLine(
                        text: String(new[lineStart..<index]),
                        isInserted: insertedRange.lowerBound <= lineStart && index <= insertedRange.upperBound
                    )
                )
                lineStart = index + 1
            }
        }
        return lines
    }

    /// 行の並びをブロック列にする。新しく入った行だけ markdown の記法を解釈し、
    /// 元からあった行は文字どおりの段落にする。
    static func blocks(lines: [EditorLine]) -> [Block] {
        var blocks: [Block] = []
        // 連続するチェックリスト行を 1 つの checklist ブロックにまとめるためのバッファ。
        var checklistItems: [ChecklistItem] = []

        func flushChecklist() {
            if !checklistItems.isEmpty {
                blocks.append(.checklist(items: checklistItems))
                checklistItems = []
            }
        }

        for line in lines {
            if !line.isInserted {
                flushChecklist()
                blocks.append(.paragraph(text: line.text))
                continue
            }
            if line.text.trimmingCharacters(in: .whitespaces).isEmpty {
                flushChecklist()
                blocks.append(.paragraph(text: line.text))
                continue
            }
            if let item = checklistItem(fromLine: line.text) {
                checklistItems.append(item)
                continue
            }
            flushChecklist()
            if let heading = heading(fromLine: line.text) {
                blocks.append(heading)
            } else if let image = image(rawLine: line.text) {
                blocks.append(image)
            } else if let details = details(rawLine: line.text) {
                blocks.append(details)
            } else {
                blocks.append(.paragraph(text: line.text))
            }
        }
        flushChecklist()
        return blocks
    }

    /// Windows 由来のクリップボード等の CRLF・CR を LF に揃えたテキスト。
    /// Swift の Character は CRLF を1文字として扱うため、揃えないと contains("\n") や
    /// components(separatedBy: "\n") が改行を見つけられず、行末にも \r が残る。
    static func normalizingNewlines(text: String) -> String {
        text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
    }

    /// ブロック列を markdown 文字列にする。ブロック間は空行で区切り、blocks(fromMarkdown:) と往復できる形にする。
    static func markdown(blocks: [Block]) -> String {
        blocks.map { block -> String in
            switch block {
            case .heading(_, let level, let text):
                return String(repeating: "#", count: level) + " " + text
            case .paragraph(_, let text):
                return text
            case .checklist(_, let items):
                return items.map { "- [\($0.done ? "x" : " ")] \($0.text)" }.joined(separator: "\n")
            case .image(_, _, let rawMarkdown):
                return rawMarkdown
            case .details(_, _, _, let rawMarkdown):
                return rawMarkdown
            }
        }
        .joined(separator: "\n\n")
    }

    /// サポートする見出しの記法。並び順が見出しレベル(先頭が「# 」)にあたる。
    static let headingPrefixes: [String] = (1...3).map { String(repeating: "#", count: $0) + " " }

    /// 未完了のチェックリスト項目の記法。
    static let uncheckedPrefix = "- [ ] "

    /// 完了したチェックリスト項目の記法。
    static let checkedPrefix = "- [x] "

    /// 「# 」〜「### 」で始まる見出し行。「#### 」以上はサポート外として nil を返し、段落に落とす。
    private static func heading(fromLine line: String) -> Block? {
        for (index, prefix) in headingPrefixes.enumerated() {
            if line.hasPrefix(prefix) {
                return .heading(
                    level: index + 1,
                    text: String(line.dropFirst(prefix.count)).trimmingCharacters(in: .whitespaces)
                )
            }
        }
        return nil
    }

    /// 「- [ ] 」「- [x] 」で始まるチェックリスト行。貼り付けで入った行の記法を剥がすため、
    /// 編集ヘルパー(updateChecklistItem)からも使う。
    static func checklistItem(fromLine line: String) -> ChecklistItem? {
        if line.hasPrefix(uncheckedPrefix) {
            return ChecklistItem(text: String(line.dropFirst(uncheckedPrefix.count)), done: false)
        }
        if line.lowercased().hasPrefix(checkedPrefix) {
            return ChecklistItem(text: String(line.dropFirst(checkedPrefix.count)), done: true)
        }
        return nil
    }

    /// <img> タグの行。表示ラベルは alt 属性、無ければ src 属性から取り、書き戻し用に元の行を保持する。
    private static func image(rawLine: String) -> Block? {
        if !hasTag(name: "img", line: rawLine) {
            return nil
        }
        return .image(
            label: attributeValue(name: "alt", line: rawLine) ?? attributeValue(name: "src", line: rawLine) ?? "",
            rawMarkdown: rawLine
        )
    }

    /// <details> タグの行。<summary> の中身を要約に、open 属性の有無を開閉状態に読み、書き戻し用に元の行を保持する。
    private static func details(rawLine: String) -> Block? {
        if !hasTag(name: "details", line: rawLine) {
            return nil
        }
        return .details(
            summary: detailsSummary(line: rawLine) ?? "",
            isCollapsed: !detailsIsOpen(line: rawLine),
            rawMarkdown: rawLine
        )
    }

    /// img・details の行の、タグと要約の外に空白以外の文字があるか。details の中に書いた本文も、画面に見せるのは
    /// 要約だけのため、あるものとして数える。
    /// 開始タグが閉じていない行 (引用符の閉じ忘れなど) は、どこまでがタグかを決められないため true を返す。
    /// details の属性値の中に要約か閉じタグがある行も、引用符の閉じ忘れと見分けられないため、そこから後ろを
    /// タグの外として数える。
    static func hasTextOutsideTag(htmlLine: String) -> Bool {
        guard let tagEnd = tagEnd(line: htmlLine, start: htmlLine.startIndex) else {
            return true
        }
        if hasTag(name: "img", line: htmlLine) {
            return !htmlLine[tagEnd...].dropFirst().allSatisfy(\.isWhitespace)
        }
        let displayedOrTagRanges = [
            detailsSummaryTagRanges(line: htmlLine).map { $0.opening.lowerBound..<$0.closing.upperBound },
            closingTagRange(name: "details", line: htmlLine, start: htmlLine.startIndex),
        ].compactMap { $0 }
        var outsideRanges = RangeSet(
            displayedOrTagRanges.map(\.lowerBound).reduce(htmlLine.index(after: tagEnd), min)..<htmlLine.endIndex
        )
        for range in displayedOrTagRanges {
            outsideRanges.remove(contentsOf: range)
        }
        return !htmlLine[outsideRanges].allSatisfy(\.isWhitespace)
    }

    /// タグ名がちょうど name の開始タグで始まる行かどうか。<details-panel> や <img-card> のような
    /// name を接頭辞に持つ別タグを誤認しないよう、タグ名の直後が空白・>・/> であることまで見る。
    private static func hasTag(name: String, line: String) -> Bool {
        if !line.hasPrefix("<\(name)") {
            return false
        }
        let afterTagName = line.index(line.startIndex, offsetBy: "<\(name)".count)
        if afterTagName == line.endIndex {
            return false
        }
        return line[afterTagName].isWhitespace || line[afterTagName] == ">" || line[afterTagName] == "/"
    }

    /// start から探した、引用符の外にある最初の >。<details title="a > b"> のように
    /// 引用符付きの属性値が > を含んでも、値の中を開始タグの終端と誤認しない。
    private static func tagEnd(line: String, start: String.Index) -> String.Index? {
        var quote: Character?
        var index = start
        while index < line.endIndex {
            let character = line[index]
            if let currentQuote = quote {
                if character == currentQuote {
                    quote = nil
                }
            } else if character == "\"" || character == "'" {
                quote = character
            } else if character == ">" {
                return index
            }
            index = line.index(after: index)
        }
        return nil
    }

    /// start から探した、name の最初の閉じタグの範囲。無ければ nil。
    private static func closingTagRange(name: String, line: String, start: String.Index) -> Range<String.Index>? {
        // HTML の閉じタグは、タグ名の大文字と小文字を区別せず、> の前の空白を許す。
        line.range(of: "</\(name)\\s*>", options: [.regularExpression, .caseInsensitive], range: start..<line.endIndex)
    }

    /// 要約を挟む summary の開始タグ (属性付きも許す) と閉じタグの範囲。どちらかのタグが無ければ nil。
    private static func detailsSummaryTagRanges(line: String) -> (opening: Range<String.Index>, closing: Range<String.Index>)? {
        guard let summaryStart = line.range(of: "<summary"),
            let summaryTagEnd = tagEnd(line: line, start: summaryStart.upperBound),
            let summaryClose = closingTagRange(name: "summary", line: line, start: summaryTagEnd)
        else {
            return nil
        }
        return (summaryStart.lowerBound..<line.index(after: summaryTagEnd), summaryClose)
    }

    /// summary の開始タグと閉じタグに挟まれた要約。summary のタグがそろっていなければ nil。
    private static func detailsSummary(line: String) -> String? {
        detailsSummaryTagRanges(line: line).map { String(line[$0.opening.upperBound..<$0.closing.lowerBound]) }
    }

    /// details の開始タグ (最初の > まで) にある open 属性の範囲 (直前の空白を含む)。無ければ nil。
    /// 属性を先頭から順に読み、引用符付きの値の中は読み飛ばすため、値の文中や summary の文中の
    /// 「open」には反応しない。値なし (open) と値付き (open="…" / open='…' / open=xxx、= の前後の空白も許す)
    /// の両方を1つの属性として扱う。
    private static func detailsOpenAttributeRange(line: String) -> Range<String.Index>? {
        guard hasTag(name: "details", line: line), let tagEnd = tagEnd(line: line, start: line.startIndex) else {
            return nil
        }
        var index = line.index(line.startIndex, offsetBy: "<details".count)
        while index < tagEnd {
            if !line[index].isWhitespace {
                // 属性の区切りの空白が無い行 (<detailsx 等) は details のタグとして扱わない。
                return nil
            }
            let attributeStart = index
            while index < tagEnd && line[index].isWhitespace {
                index = line.index(after: index)
            }
            let nameStart = index
            while index < tagEnd && !line[index].isWhitespace && line[index] != "=" {
                index = line.index(after: index)
            }
            let name = line[nameStart..<index]
            // = と値が続けば、引用符の対応を守って値の終わりまで読み進める。
            var afterValue = index
            while afterValue < tagEnd && line[afterValue].isWhitespace {
                afterValue = line.index(after: afterValue)
            }
            if afterValue < tagEnd && line[afterValue] == "=" {
                afterValue = line.index(after: afterValue)
                while afterValue < tagEnd && line[afterValue].isWhitespace {
                    afterValue = line.index(after: afterValue)
                }
                if afterValue < tagEnd && (line[afterValue] == "\"" || line[afterValue] == "'") {
                    let quote = line[afterValue]
                    afterValue = line.index(after: afterValue)
                    while afterValue < tagEnd && line[afterValue] != quote {
                        afterValue = line.index(after: afterValue)
                    }
                    if afterValue < tagEnd {
                        afterValue = line.index(after: afterValue)
                    }
                } else {
                    while afterValue < tagEnd && !line[afterValue].isWhitespace {
                        afterValue = line.index(after: afterValue)
                    }
                }
                index = afterValue
            }
            // HTML の属性名は ASCII 大文字小文字を区別しないため、<details OPEN> も開いた状態として読む。
            if name.lowercased() == "open" {
                return attributeStart..<index
            }
        }
        return nil
    }

    /// details 行の開始タグ (最初の > まで) に open 属性があるかどうか。
    private static func detailsIsOpen(line: String) -> Bool {
        detailsOpenAttributeRange(line: line) != nil
    }

    /// details 行の開始タグの open 属性を付け外しした行。opens が true なら追加、false なら (重複していればすべて) 除去する。
    /// summary 以外の属性や書き方は元の行のまま保ち、open が先頭以外の位置にあっても重複させない。
    static func togglingDetailsOpenAttribute(rawMarkdown: String, opens: Bool) -> String {
        if opens {
            // 既に open が付いている行はそのまま返す(冪等)。
            if detailsIsOpen(line: rawMarkdown) {
                return rawMarkdown
            }
            return rawMarkdown.replacing("<details", with: "<details open", maxReplacements: 1)
        }
        var closed = rawMarkdown
        while let range = detailsOpenAttributeRange(line: closed) {
            closed.removeSubrange(range)
        }
        return closed
    }

    /// name="値" 形式の HTML 属性値を取り出す。
    private static func attributeValue(name: String, line: String) -> String? {
        firstMatch(pattern: "\(name)=\"([^\"]*)\"", line: line)
    }

    /// pattern の最初のキャプチャグループにマッチした文字列を返す。
    private static func firstMatch(pattern: String, line: String) -> String? {
        let source = line as NSString
        let regex = try? NSRegularExpression(pattern: pattern)
        let match = regex?.firstMatch(in: line, range: NSRange(location: 0, length: source.length))
        guard let match, match.numberOfRanges > 1 else {
            return nil
        }
        return source.substring(with: match.range(at: 1))
    }
}

// MARK: - ブロックの取り出し

// エディタ各画面が本文ブロックから必要な要素を取り出すためのヘルパー。
nonisolated extension [Block] {
    /// 段落のテキストを出現順に取り出す。
    var paragraphTexts: [String] {
        compactMap { if case .paragraph(_, let text) = $0 { return text } else { return nil } }
    }

    /// 見出しのテキストを出現順に取り出す。
    var headingTexts: [String] {
        compactMap { if case .heading(_, _, let text) = $0 { return text } else { return nil } }
    }

    /// 最初のチェックリストの項目。チェックリストが無ければ空配列。
    var firstChecklistItems: [ChecklistItem] {
        compactMap { if case .checklist(_, let items) = $0 { return items } else { return nil } }.first ?? []
    }

    /// 最初の img ブロックのラベル。
    var firstImageLabel: String? {
        compactMap { if case .image(_, let label, _) = $0 { return label } else { return nil } }.first
    }

    /// 最初の details ブロックの要約。
    var firstDetailsSummary: String? {
        compactMap { if case .details(_, let summary, _, _) = $0 { return summary } else { return nil } }.first
    }
}

// MARK: - 編集

// エディタがブロックを直接書き換えるためのヘルパー。View から切り離した純粋関数として置き、
// 書き換えた結果が markdown と往復することをユニットテストで確かめられるようにする。
nonisolated extension Block {
    /// 入力欄で編集できる本文。チェックリスト・img・details は項目や属性が中身にあたるため nil。
    var editableText: String? {
        switch self {
        case .heading(_, _, let text): return text
        case .paragraph(_, let text): return text
        case .checklist, .image, .details: return nil
        }
    }

    /// このブロックで最初に文字を入力できる欄の id。見出し・段落はブロック自身、チェックリストは先頭の項目。
    /// 文字を入力できる欄が無ければ nil。
    var firstEditableFieldID: UUID? {
        switch self {
        case .heading(let id, _, _): return id
        case .paragraph(let id, _): return id
        case .checklist(_, let items): return items.first?.id
        case .image, .details: return nil
        }
    }

    /// このブロックで最後に文字を入力できる欄の id。見出し・段落はブロック自身、チェックリストは末尾の項目。
    /// 文字を入力できる欄が無ければ nil。
    var lastEditableFieldID: UUID? {
        switch self {
        case .heading(let id, _, _): return id
        case .paragraph(let id, _): return id
        case .checklist(_, let items): return items.last?.id
        case .image, .details: return nil
        }
    }

    /// 本文を差し替えたブロック。id は保ち、入力欄の同一性(フォーカスと日本語入力の変換中テキスト)を壊さない。
    func replacing(editableText: String) -> Block {
        switch self {
        case .heading(let id, let level, _): return .heading(id: id, level: level, text: editableText)
        case .paragraph(let id, _): return .paragraph(id: id, text: editableText)
        case .checklist, .image, .details: return self
        }
    }

    /// 改行で分けたブロック列。Return が入力欄に改行として入るプラットフォームでは、改行をブロックの
    /// 区切りとして扱う。貼り付けで複数行が一度に入る経路も兼ねるため、新しく入った行は markdown の
    /// 記法を解釈してブロックにし、コピーしたチェックリスト・見出しの構造を保って貼り付けられる
    /// ようにする(issue #100)。元からあった行(Return を押しただけの行や、貼り付けの前後に残る行)は
    /// 文字のまま段落にし、先頭行はさらに元のブロックの種類と id も保つ。id の維持は入力欄の同一性
    /// (フォーカスと日本語入力の変換中テキスト)を壊さないため(issue #86)。
    /// 改行が無ければ nil を返し、分割しないことを示す。
    /// - Parameter originalText: この入力より前の本文。どの行が新しく入ったかの判定に使う。
    func splitByNewlines(originalText: String) -> [Block]? {
        if let editableText, Block.normalizingNewlines(text: editableText).contains("\n") {
            var parsed = Block.blocks(lines: Block.editorLines(originalText: originalText, newText: editableText))
            // 先頭行が記法として解釈されなかったときは、元のブロックの種類と id を保つ。
            if case .paragraph(_, let text) = parsed[0] {
                parsed[0] = replacing(editableText: text)
            }
            return parsed
        }
        return nil
    }

    /// 記法だけを打ち終えた段落が変わる先のブロック。変わらなければ nil。
    /// 「# 」「- [ ] 」まで入力した時点で見出し・チェックリストへ変え、記法を書いたまま編集を続けさせない。
    /// 記法に続く本文まで入力された状態では変換しない。日本語入力の変換中にブロックを差し替えると
    /// 組み立て中の文字が失われるため(issue #86)、変換が始まっていない記法だけの状態に限る。
    static func converted(paragraphText: String) -> Block? {
        if let level = headingPrefixes.firstIndex(of: paragraphText) {
            return .heading(level: level + 1, text: "")
        }
        if paragraphText == uncheckedPrefix {
            return .checklist(items: [ChecklistItem(text: "", done: false)])
        }
        if paragraphText.lowercased() == checkedPrefix {
            return .checklist(items: [ChecklistItem(text: "", done: true)])
        }
        return nil
    }
}

nonisolated extension [Block] {
    /// 先頭の入力欄の id。文字を入力できるブロックが無ければ nil。
    var firstEditableFieldID: UUID? {
        compactMap(\.firstEditableFieldID).first
    }

    /// 本文が空の見出し・段落と、本文が空のチェックリスト項目を落としたブロック列。
    /// 空の本文を markdown にすると記法の断片(「# 」「- [ ] 」)だけが残り、読み直したときに
    /// 別のブロックとして解釈されてしまうため、日記へ書き戻す前に取り除く。
    var withoutEmptyText: [Block] {
        compactMap { block -> Block? in
            switch block {
            case .heading(_, _, let text), .paragraph(_, let text):
                return text.trimmingCharacters(in: .whitespaces).isEmpty ? nil : block
            case .checklist(let id, let items):
                let remaining = items.filter { !$0.text.trimmingCharacters(in: .whitespaces).isEmpty }
                return remaining.isEmpty ? nil : Block.checklist(id: id, items: remaining)
            case .image, .details:
                return block
            }
        }
    }

    /// 見出し・段落の本文を書き換える。記法だけを打ち終えたブロックは見出し・チェックリストへ変え、
    /// 改行が入力されたブロックはそこで分ける。入力欄が変わったときだけ、続けて入力する欄の id を返す。
    mutating func updateEditableText(blockID: UUID, text: String) -> UUID? {
        if let index = firstIndex(where: { $0.id == blockID }) {
            if case .paragraph = self[index], let converted = Block.converted(paragraphText: text) {
                self[index] = converted
                return converted.firstEditableFieldID
            }
            let originalText = self[index].editableText ?? ""
            let updated = self[index].replacing(editableText: text)
            if let split = updated.splitByNewlines(originalText: originalText) {
                // 貼り付けの末尾が img・details だと、続きを書く入力欄が無くなる。空の段落を足して書き続けられるようにする。
                let blocks = split.last?.lastEditableFieldID == nil ? split + [Block.paragraph(text: "")] : split
                replaceSubrange(index...index, with: blocks)
                return blocks.last?.lastEditableFieldID
            }
            self[index] = updated
        }
        return nil
    }

    /// 見出し・段落の直後に空の段落を足す。Return が改行ではなく確定として届くプラットフォームで、
    /// 次のブロックを書きはじめられるようにする。続けて入力する欄の id を返す。
    mutating func insertParagraph(afterBlockID blockID: UUID) -> UUID? {
        if let index = firstIndex(where: { $0.id == blockID }) {
            let paragraph = Block.paragraph(text: "")
            insert(paragraph, at: index + 1)
            return paragraph.id
        }
        return nil
    }

    /// チェックリスト項目の本文を書き換える。改行が入力された項目はそこで分けて次の項目にし、
    /// 本文の無い項目で改行したときはリストから抜けて段落にする。
    /// 入力欄が変わったときだけ、続けて入力する欄の id を返す。
    mutating func updateChecklistItem(itemID: UUID, text: String) -> UUID? {
        if let indexes = checklistIndexes(itemID: itemID), case .checklist(let id, var items) = self[indexes.blockIndex] {
            let normalizedText = Block.normalizingNewlines(text: text)
            if normalizedText.contains("\n") {
                // 貼り付けで入った「- [ ] 」「- [x] 」の行は記法を剥がして完了状態ごと項目にし、
                // コピーしたチェックリストの構造を保って貼り付けられるようにする(issue #100)。
                // 記法を剥がすのは新しく入った行だけで、元からあった行(Return を押しただけの行や
                // 貼り付けの前後に残る行)は文字のまま残し、既存項目を短縮・完了化しない。
                let lines = Block.editorLines(originalText: items[indexes.itemIndex].text, newText: text)
                if lines.allSatisfy(\.text.isEmpty) {
                    return exitChecklist(blockIndex: indexes.blockIndex, itemIndex: indexes.itemIndex)
                }
                if lines[0].isInserted, let firstItem = Block.checklistItem(fromLine: lines[0].text) {
                    items[indexes.itemIndex].text = firstItem.text
                    items[indexes.itemIndex].done = firstItem.done
                } else {
                    items[indexes.itemIndex].text = lines[0].text
                }
                let addedItems = lines.dropFirst().map { line in
                    if line.isInserted, let item = Block.checklistItem(fromLine: line.text) {
                        return item
                    }
                    return ChecklistItem(text: line.text, done: false)
                }
                items.insert(contentsOf: addedItems, at: indexes.itemIndex + 1)
                self[indexes.blockIndex] = .checklist(id: id, items: items)
                return addedItems.last?.id
            }
            items[indexes.itemIndex].text = text
            self[indexes.blockIndex] = .checklist(id: id, items: items)
        }
        return nil
    }

    /// チェックリスト項目の直後に空の項目を足す。本文の無い項目からはリストを抜けて段落にする。
    /// Return が改行ではなく確定として届くプラットフォーム用。続けて入力する欄の id を返す。
    mutating func insertChecklistItem(afterItemID itemID: UUID) -> UUID? {
        if let indexes = checklistIndexes(itemID: itemID), case .checklist(let id, var items) = self[indexes.blockIndex] {
            if items[indexes.itemIndex].text.isEmpty {
                return exitChecklist(blockIndex: indexes.blockIndex, itemIndex: indexes.itemIndex)
            }
            let addedItem = ChecklistItem(text: "", done: false)
            items.insert(addedItem, at: indexes.itemIndex + 1)
            self[indexes.blockIndex] = .checklist(id: id, items: items)
            return addedItem.id
        }
        return nil
    }

    /// 本文の無いチェックリスト項目からリストを抜けて段落にする。空の項目でのバックスペースで
    /// チェックボックスを外す経路用(issue #108)。本文のある項目では何もせず、バックスペースを
    /// 通常の文字削除のままにする。リストから抜けたときだけ、続けて入力する段落の id を返す。
    mutating func exitChecklist(emptyItemID itemID: UUID) -> UUID? {
        if let indexes = checklistIndexes(itemID: itemID), case .checklist(_, let items) = self[indexes.blockIndex],
            items[indexes.itemIndex].text.isEmpty
        {
            return exitChecklist(blockIndex: indexes.blockIndex, itemIndex: indexes.itemIndex)
        }
        return nil
    }

    /// チェックリスト項目の完了を設定する。
    mutating func setChecklistItemDone(itemID: UUID, done: Bool) {
        if let indexes = checklistIndexes(itemID: itemID), case .checklist(let id, var items) = self[indexes.blockIndex] {
            items[indexes.itemIndex].done = done
            self[indexes.blockIndex] = .checklist(id: id, items: items)
        }
    }

    /// details の開閉を反転する。書き戻し用の rawMarkdown 側も open 属性を付け外しして裏返す。
    mutating func toggleDetails(blockID: UUID) {
        if let index = firstIndex(where: { $0.id == blockID }), case .details(let id, let summary, let isCollapsed, let rawMarkdown) = self[index] {
            self[index] = .details(
                id: id,
                summary: summary,
                isCollapsed: !isCollapsed,
                rawMarkdown: Block.togglingDetailsOpenAttribute(rawMarkdown: rawMarkdown, opens: isCollapsed)
            )
        }
    }

    /// 項目を持つチェックリストの位置と、その中の項目の位置。
    private func checklistIndexes(itemID: UUID) -> (blockIndex: Int, itemIndex: Int)? {
        for (blockIndex, block) in enumerated() {
            if case .checklist(_, let items) = block, let itemIndex = items.firstIndex(where: { $0.id == itemID }) {
                return (blockIndex, itemIndex)
            }
        }
        return nil
    }

    /// チェックリストから項目を取り除き、その項目があった位置に空の段落を置く。
    /// 途中の項目から抜けたときは前後の項目を別々のチェックリストに分け、その間に段落を挟む
    /// (段落をリスト全体の後ろへ動かすと、入力位置と項目の順序が変わってしまうため)。
    /// 前後に項目が無い側のチェックリストは作らない。続けて入力する段落の id を返す。
    private mutating func exitChecklist(blockIndex: Int, itemIndex: Int) -> UUID? {
        if case .checklist(let id, let items) = self[blockIndex] {
            let paragraph = Block.paragraph(text: "")
            var replacement: [Block] = []
            // この extension 内で Array と書くと Array<Block> に束縛されるため、要素型を明示する。
            if itemIndex > 0 {
                replacement.append(.checklist(id: id, items: Array<ChecklistItem>(items[..<itemIndex])))
            }
            replacement.append(paragraph)
            if itemIndex + 1 < items.count {
                replacement.append(.checklist(items: Array<ChecklistItem>(items[(itemIndex + 1)...])))
            }
            replaceSubrange(blockIndex...blockIndex, with: replacement)
            return paragraph.id
        }
        return nil
    }
}
