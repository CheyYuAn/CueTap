import CoreGraphics

/// Translate demo actions into balanced key events on the US-English physical layout. The session owns
/// interception; this object owns only the modifier state delivered to the app.
final class KeyboardOutput {
    private enum OutputError: Error { case unsupportedCharacter, allocationFailed }
    static let eventMarker: Int64 = 0x435545544150
    private let source = CGEventSource(stateID: .privateState)!
    private var deliveredFlags: CGEventFlags = []

    func notePassedFlags(_ flags: CGEventFlags) {
        deliveredFlags = flags
    }

    private func post(_ event: CGEvent, proxy: CGEventTapProxy?) {
        event.setIntegerValueField(.eventSourceUserData, value: Self.eventMarker)
        if let proxy { event.tapPostEvent(proxy) }
        else { event.post(tap: .cgSessionEventTap) }
    }

    func synchronizeModifiers(_ flags: CGEventFlags, proxy: CGEventTapProxy?) {
        let keys: [(CGEventFlags, CGKeyCode)] = [(.maskCommand, 55), (.maskShift, 56),
            (.maskAlternate, 58), (.maskControl, 59), (.maskSecondaryFn, 63), (.maskAlphaShift, 57)]
        for (flag, key) in keys where deliveredFlags.contains(flag) != flags.contains(flag) {
            if flags.contains(flag) { deliveredFlags.insert(flag) }
            else { deliveredFlags.remove(flag) }
            if let event = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: false) {
                event.type = .flagsChanged
                event.flags = deliveredFlags
                post(event, proxy: proxy)
            }
        }
        deliveredFlags = flags
    }

    func emit(_ action: DemoAction, proxy: CGEventTapProxy?) throws {
        switch action {
        case .switchInput: return // The session changes the input source; no key goes to the application.
        case .left: try press(123, proxy: proxy)
        case .right: try press(124, proxy: proxy)
        case .enter: try press(36, proxy: proxy)
        case .tab: try press(48, proxy: proxy)
        case .backspace: try press(51, proxy: proxy)
        case .character(let character):
            guard let stroke = USKeyboardLayout.stroke(for: character) else {
                throw OutputError.unsupportedCharacter
            }
            try press(stroke.keyCode, flags: stroke.shifted ? .maskShift : [], proxy: proxy)
        case .commit(let text, let letters):
            // The candidate the input method would pick depends on the user's typing history, so take
            // the letters back and insert the exact text. Backspace per letter leaves the same result
            // whether they were being composed or had landed in the document as Latin text.
            for _ in 0..<letters { try press(51, proxy: proxy) }
            // Space is a printing key that no input method reads as spelling; the text rides on it.
            try press(49, text: text, proxy: proxy)
        }
    }

    private func press(_ key: CGKeyCode, flags: CGEventFlags = [], text: String? = nil, proxy: CGEventTapProxy?) throws {
        guard let down = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: true),
              let up = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: false) else {
            throw OutputError.allocationFailed
        }
        if let text {
            let units = Array(text.utf16)
            for event in [down, up] { event.keyboardSetUnicodeString(stringLength: units.count, unicodeString: units) }
        }
        synchronizeModifiers(flags, proxy: proxy)
        down.flags = flags
        up.flags = flags
        post(down, proxy: proxy)
        post(up, proxy: proxy)
        synchronizeModifiers([], proxy: proxy)
    }

}
