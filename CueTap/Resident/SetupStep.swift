import AppKit
import CoreGraphics

/// What has to be in place before a demo can run, in the order the menu lists it.
enum SetupStep: String, CaseIterable {
    case inputMonitoring, accessibility, englishInput

    static func missing(in permissions: PermissionStatus) -> [SetupStep] {
        allCases.filter {
            switch $0 {
            case .inputMonitoring: return !permissions.listen
            case .accessibility: return !permissions.post
            case .englishInput: return !permissions.englishInputSource
            }
        }
    }

    /// The system prompt, which also puts the right program on the list in System Settings.
    /// It comes up once and never again. An input source has none.
    func request() {
        switch self {
        case .inputMonitoring: CGRequestListenEventAccess()
        case .accessibility: CGRequestPostEventAccess()
        case .englishInput: break
        }
    }

    func openSystemSettings() {
        let page: String
        switch self {
        case .inputMonitoring: page = "com.apple.preference.security?Privacy_ListenEvent"
        case .accessibility: page = "com.apple.preference.security?Privacy_Accessibility"
        case .englishInput: page = "com.apple.Keyboard-Settings.extension"
        }
        if let url = URL(string: "x-apple.systempreferences:\(page)") { NSWorkspace.shared.open(url) }
    }
}
