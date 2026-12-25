import Foundation

/// What the keyboard is set to while a demo runs. Every segment starts in English.
enum InputLanguage: String, Codable {
    case english, chinese
}

enum DemoAction: Equatable {
    case character(Character)
    case left, right, enter, tab, backspace
    /// The Chinese/English key: one press moves to the other input source.
    case switchInput(InputLanguage)
    /// Put finished Chinese text in place of the pinyin letters typed just before it. Full-width
    /// punctuation is the same thing with no letters to replace.
    case commit(String, letters: Int)
}

struct ScriptError: Error, CustomStringConvertible {
    let description: String
    init(_ message: String) { description = message }
}

/// Expand configuration before playback. Playback has no file I/O.
struct DemoSegment: Equatable {
    let name: String
    var description: String = ""
    let actions: [DemoAction]
    var usesChinese: Bool { actions.contains(.switchInput(.chinese)) }
}
