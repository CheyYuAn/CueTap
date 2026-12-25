import Carbon
import Foundation

/// Holds the input source at the language the demo needs, and gives the user's own back afterwards.
final class DemoInputSource {
    private let access: InputSourceAccess
    private var originalID: String?
    private var identifiers: [InputLanguage: String] = [:]

    init(access: InputSourceAccess = SystemInputSourceAccess()) { self.access = access }

    func synchronize(active: Bool, language: InputLanguage = .english) throws {
        guard active else { try restore(); return }
        let wanted = try identifier(for: language)
        let current = try access.currentID()
        if originalID == nil { originalID = current }
        if current != wanted { try access.select(wanted) }
    }

    /// Whether the system is already using this language, however it got there.
    func isCurrent(_ language: InputLanguage) -> Bool {
        guard let current = try? access.currentID(), let wanted = try? identifier(for: language) else { return false }
        return current == wanted
    }

    var hasPinyin: Bool { (try? access.pinyinID()) != nil }

    private func identifier(for language: InputLanguage) throws -> String {
        if let known = identifiers[language] { return known }
        let found = language == .english ? try access.englishID() : try access.pinyinID()
        identifiers[language] = found
        return found
    }

    func restore() throws {
        guard let originalID else { return }
        do {
            if try access.currentID() != originalID { try access.select(originalID) }
        } catch {
            // Keep the snapshot so shutdown cleanup can retry instead of losing it.
            throw SessionError.unavailable("Could not restore input source (\(originalID)): \(error)")
        }
        self.originalID = nil
        identifiers = [:]
    }

    deinit { try? restore() }
}
