import Foundation

public enum Slug {
    /// 英小文字・数字・ハイフンだけの slug。変換できない文字は消える。
    public static func ascii(_ text: String) -> String {
        let folded = (text.applyingTransform(.stripDiacritics, reverse: false) ?? text).lowercased()
        var words: [String] = []
        var current = ""
        for scalar in folded.unicodeScalars {
            if scalar.isASCII, ("a"..."z").contains(Character(scalar)) || ("0"..."9").contains(Character(scalar)) {
                current.unicodeScalars.append(scalar)
            } else if !current.isEmpty {
                words.append(current)
                current = ""
            }
        }
        if !current.isEmpty { words.append(current) }
        return words.joined(separator: "-")
    }

    /// 日本語などを残す slug。ファイル名に使えない文字・制御文字・絵文字を除く。
    public static func localized(_ text: String) -> String {
        var kept = String.UnicodeScalarView()
        for scalar in text.unicodeScalars {
            if scalar == "/" || scalar == ":" || scalar == "\0" { continue }
            let category = scalar.properties.generalCategory
            if category == .control || category == .format { continue }
            if isEmoji(scalar) { continue }
            kept.append(scalar)
        }
        var hyphenated = ""
        var inSpace = false
        for scalar in kept {
            if scalar.properties.isWhitespace {
                inSpace = true
            } else {
                if inSpace { hyphenated.append("-"); inSpace = false }
                hyphenated.unicodeScalars.append(scalar)
            }
        }
        if inSpace { hyphenated.append("-") }
        return hyphenated.trimmingCharacters(in: CharacterSet(charactersIn: ".-").union(.whitespacesAndNewlines))
    }

    private static func isEmoji(_ scalar: Unicode.Scalar) -> Bool {
        // 数字や # * は isEmoji だが、絵文字ではないので残す
        if scalar.properties.isEmojiPresentation { return true }
        if scalar.properties.isEmoji && scalar.value > 0x00FF { return true }
        // 異体字選択子・ゼロ幅接合子・肌色修飾子
        return scalar.value == 0xFE0F || scalar.value == 0x200D || (0x1F3FB...0x1F3FF).contains(scalar.value)
    }
}
