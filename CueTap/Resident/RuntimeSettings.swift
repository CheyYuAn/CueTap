import Foundation
import Darwin

struct RuntimeSettings: Codable {
    var configurationPath: String?
    var hotkey = DemoHotkey.default.label
    var advanceShortcut = SegmentAdvanceShortcut.default.label

    var arrowHints = true
    /// Permissions the system has asked for once. It does not ask twice, so after that a click opens System Settings.
    var requestedPermissions: [String] = []

    enum CodingKeys: String, CodingKey { case configurationPath, hotkey, advanceShortcut, arrowHints, requestedPermissions }
    init(configurationPath: String? = nil, hotkey: String = DemoHotkey.default.label,
         advanceShortcut: String = SegmentAdvanceShortcut.default.label) {
        self.configurationPath = configurationPath; self.hotkey = hotkey; self.advanceShortcut = advanceShortcut
    }
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        configurationPath = try values.decodeIfPresent(String.self, forKey: .configurationPath)
        hotkey = try values.decodeIfPresent(String.self, forKey: .hotkey) ?? DemoHotkey.default.label
        advanceShortcut = try values.decodeIfPresent(String.self, forKey: .advanceShortcut) ?? SegmentAdvanceShortcut.default.label
        arrowHints = try values.decodeIfPresent(Bool.self, forKey: .arrowHints) ?? true
        requestedPermissions = try values.decodeIfPresent([String].self, forKey: .requestedPermissions) ?? []
    }
}
