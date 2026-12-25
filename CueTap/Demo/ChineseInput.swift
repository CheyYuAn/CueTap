import Foundation

/// Which characters belong to which input language, shared by configuration validation and the compiler.
enum ChineseInput {
    /// Quartz drops anything past 20 UTF-16 units in the string of one keyboard event.
    static let maximumTextLength = 20

    static let punctuation: Set<Character> = Set("，。、；：？！“”‘’（）《》〈〉【】〖〗「」『』〔〕…—·～￥％")

    /// A character that is typed by spelling it.
    static func isHan(_ character: Character) -> Bool {
        character.unicodeScalars.count == 1 && character.unicodeScalars.first!.properties.isIdeographic
    }

    static func isPinyin(_ letters: String) -> Bool {
        !letters.isEmpty && letters.utf8.allSatisfy { (UInt8(ascii: "a")...UInt8(ascii: "z")).contains($0) }
    }

    /// Text that one pinyin entry can produce.
    static func isWord(_ text: String) -> Bool {
        !text.isEmpty && text.utf16.count <= maximumTextLength && text.allSatisfy(isHan)
    }

    /// The language a directly typed character needs, or nil when it comes out the same in both.
    /// The pinyin input source would take ASCII letters as spelling and turn ASCII punctuation full-width.
    static func language(for character: Character) -> InputLanguage? {
        if punctuation.contains(character) { return .chinese }
        return " 0123456789\n\t".contains(character) ? nil : .english
    }
}
