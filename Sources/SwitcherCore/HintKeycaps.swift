/// 底部操作提示条的「键帽化」拆分。
///
/// 文案模板来自本地化字符串，按键位置用 `%1$@`、`%2$@`…（或顺序的 `%@`）占位，
/// 拆成「文字 / 键帽」交替的片段，由 App 侧把键帽渲染成微型胶囊。
/// 这样中英文语序不同也不用改代码，只改模板。
public enum HintToken: Equatable, Sendable {
    case text(String)
    case key(String)
}

public enum SwitcherHint {
    /// 提示条用哪一句模板。
    public enum Kind: Equatable, Sendable {
        /// 有窗口可选：松开 ⌘ 前往 · Tab / 方向键挑选 · Esc 作罢。
        case navigate
        /// 空列表：只提示怎么关掉面板，不再提示挑选不存在的窗口。
        case closeOnly
    }

    public static let commandKey = "⌘"
    public static let tabKey = "Tab"
    public static let escapeKey = "Esc"
    public static let horizontalArrows = "← →"
    public static let allArrows = "↑ ↓ ← →"

    public static func kind(itemCount: Int) -> Kind {
        itemCount > 0 ? .navigate : .closeOnly
    }

    /// 单行只能左右挑选；多行时上下键也能切行，提示同步显示 `↑ ↓ ← →`。
    public static func arrowKeys(rowCount: Int) -> String {
        rowCount > 1 ? allArrows : horizontalArrows
    }

    /// 与模板占位符一一对应的键帽文字。
    /// - `.navigate`：`%1$@` = ⌘，`%2$@` = Tab，`%3$@` = 方向键，`%4$@` = Esc。
    /// - `.closeOnly`：`%1$@` = ⌘，`%2$@` = Esc。
    public static func keys(for kind: Kind, rowCount: Int) -> [String] {
        switch kind {
        case .navigate:
            return [commandKey, tabKey, arrowKeys(rowCount: rowCount), escapeKey]
        case .closeOnly:
            return [commandKey, escapeKey]
        }
    }
}

public enum KeycapTemplate {
    /// 把模板拆成片段。文字片段去掉首尾空白、空片段丢弃（间距交给视图）；
    /// 占位符序号超出 `keys` 范围时直接略过，不会崩溃。
    public static func tokens(_ template: String, keys: [String]) -> [HintToken] {
        let chars = Array(template)
        var tokens: [HintToken] = []
        var text = ""
        var position = 0
        var nextSequential = 0
        while position < chars.count {
            guard let match = placeholder(in: chars, at: position) else {
                text.append(chars[position])
                position += 1
                continue
            }
            flush(&text, into: &tokens)
            let keyIndex = match.argument ?? nextSequential
            nextSequential = keyIndex + 1
            if keys.indices.contains(keyIndex) { tokens.append(.key(keys[keyIndex])) }
            position = match.end
        }
        flush(&text, into: &tokens)
        return tokens
    }

    /// 片段拼回一句纯文字，供 VoiceOver 朗读。
    public static func plainText(_ tokens: [HintToken]) -> String {
        tokens.map { token -> String in
            switch token {
            case let .text(value), let .key(value): return value
            }
        }
        .joined(separator: " ")
    }

    struct Placeholder: Equatable {
        /// 从 0 开始的参数序号；`nil` 表示顺序占位符 `%@`。
        let argument: Int?
        /// 占位符之后第一个字符的位置。
        let end: Int
    }

    /// 识别 `%@` 与 `%n$@`（n 从 1 开始）。其他以 `%` 开头的内容按普通文字处理。
    static func placeholder(in chars: [Character], at start: Int) -> Placeholder? {
        guard chars[start] == "%" else { return nil }
        let digitsEnd = scanDigits(chars, from: start + 1)
        if digitsEnd == start + 1 {
            return character(chars, at: digitsEnd, is: "@") ? Placeholder(argument: nil, end: digitsEnd + 1) : nil
        }
        guard character(chars, at: digitsEnd, is: "$"),
              character(chars, at: digitsEnd + 1, is: "@"),
              let number = Int(String(chars[(start + 1)..<digitsEnd])),
              number >= 1
        else { return nil }
        return Placeholder(argument: number - 1, end: digitsEnd + 2)
    }

    private static func scanDigits(_ chars: [Character], from start: Int) -> Int {
        var cursor = start
        while cursor < chars.count, chars[cursor].isASCII, chars[cursor].isNumber {
            cursor += 1
        }
        return cursor
    }

    private static func character(_ chars: [Character], at index: Int, is expected: Character) -> Bool {
        index < chars.count && chars[index] == expected
    }

    private static func flush(_ text: inout String, into tokens: inout [HintToken]) {
        let trimmed = trimmingSpaces(text)
        if !trimmed.isEmpty { tokens.append(.text(trimmed)) }
        text = ""
    }

    /// 只依赖标准库的首尾空白裁剪（SwitcherCore 不引 Foundation）。
    static func trimmingSpaces(_ text: String) -> String {
        let scalars = Substring(text)
        guard let first = scalars.firstIndex(where: { !$0.isWhitespace }),
              let last = scalars.lastIndex(where: { !$0.isWhitespace })
        else { return "" }
        return String(scalars[first...last])
    }
}
