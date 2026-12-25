import Foundation

/// All calls belong to the event tap's main run loop; no asynchronous playback queue.
final class DemoController {
    enum State: Equatable { case off, arming, playing, waiting, complete }
    static let toggleKey: UInt16 = 15 // R on the Mac keyboard
    private(set) var state: State = .off
    private(set) var position = 0
    private(set) var targetPID: Int32?
    private var segments: [DemoSegment]
    private(set) var segmentIndex = 0
    private(set) var segmentPosition = 0
    var segmentCount: Int { segments.count }
    var usesChinese: Bool { segments.contains(where: \.usesChinese) }
    var segmentName: String { segments[segmentIndex].name }
    var segmentActionCount: Int { segments[segmentIndex].actions.count }
    /// The language in force at the current position of a playing segment.
    private var playingLanguage: InputLanguage = .english
    /// Everything outside a playing segment is English, including the waits between segments.
    var language: InputLanguage { state == .playing ? playingLanguage : .english }
    /// The language the next action switches to, when the next action is a switch.
    var pendingSwitch: InputLanguage? {
        guard state == .playing, case .switchInput(let target) = segments[segmentIndex].actions[segmentPosition] else { return nil }
        return target
    }
    private var waitingForPointerRelease = false
    private var hotkey: DemoHotkey
    private var downKeys: Set<UInt16> = []
    private var suppressedKeys: Set<UInt16> = []
    private var waitingForHotkeyRelease = false

    init(actions: [DemoAction], hotkey: DemoHotkey = .default) {
        self.segments = [DemoSegment(name: "Demo", actions: actions)]
        self.hotkey = hotkey
    }

    init(segments: [DemoSegment], hotkey: DemoHotkey = .default) {
        precondition(!segments.isEmpty)
        self.segments = segments
        self.hotkey = hotkey
    }

    func frontmostChanged(_ pid: Int32?) {
        if state != .off && state != .waiting && targetPID != pid { cancel() }
    }

    /// The adapter calls this only after a complete, non-dragging advance click.
    func advanceSegment(frontmostPID: Int32?, modifiers: KeyModifiers) {
        guard state == .waiting, let frontmostPID, segmentIndex + 1 < segments.count else { return }
        segmentIndex += 1
        segmentPosition = 0
        playingLanguage = .english
        targetPID = frontmostPID
        state = .arming
        waitingForPointerRelease = true
        releasePointerGate(modifiers)
    }

    private func releasePointerGate(_ modifiers: KeyModifiers) {
        if waitingForPointerRelease && modifiers.isEmpty && downKeys.isEmpty {
            waitingForPointerRelease = false
            state = .playing
        }
    }

    var canReconfigure: Bool {
        state == .off && !waitingForHotkeyRelease && downKeys.isEmpty && suppressedKeys.isEmpty
    }

    func configure(actions: [DemoAction], hotkey: DemoHotkey) throws {
        guard canReconfigure else { throw ControlError("busy", "Turn the demo off and release all keys before changing configuration or hotkey.") }
        try configure(segments: [DemoSegment(name: "Demo", actions: actions)], hotkey: hotkey)
    }

    func configure(segments: [DemoSegment], hotkey: DemoHotkey) throws {
        guard canReconfigure else { throw ControlError("busy", "Stop the demo and release all keys before changing configuration.") }
        precondition(!segments.isEmpty)
        self.segments = segments
        self.hotkey = hotkey
        position = 0
        segmentIndex = 0
        segmentPosition = 0
    }

    func cancel() {
        state = .off
        position = 0
        targetPID = nil
        waitingForHotkeyRelease = false
        waitingForPointerRelease = false
        segmentIndex = 0
        segmentPosition = 0
        // Retain suppressed keys until their physical key-up, even after cancellation.
    }

    /// Key transitions go missing while the system has the tap switched off. Forget what was held,
    /// so a release that never arrived cannot block the hotkey or a configuration change for good.
    func resynchronize() {
        guard state == .off else { return }
        downKeys.removeAll()
        suppressedKeys.removeAll()
        waitingForHotkeyRelease = false
    }

    /// The user pressed the real Chinese/English key, which arrives as a changed input source rather than a key.
    func completePendingSwitch() {
        guard pendingSwitch != nil else { return }
        _ = takeAction()
    }

    private func takeAction() -> DemoAction {
        let action = segments[segmentIndex].actions[segmentPosition]
        if case .switchInput(let target) = action { playingLanguage = target }
        position += 1
        segmentPosition += 1
        if segmentPosition == segmentActionCount {
            state = segmentIndex + 1 < segments.count ? .waiting : .complete
        }
        return action
    }

    /// `frontmostPID` is only evaluated when the answer matters. An idle resident sees every key the
    /// user types all day, and asking which application is frontmost is not free; off needs it for
    /// the one keystroke that is the hotkey.
    func handle(_ input: KeyboardInput, frontmostPID: @autoclosure () -> Int32?) -> InputDecision {
        guard !input.isSynthetic else { return InputDecision() }
        if state != .off { frontmostChanged(frontmostPID()) }

        let wasDown = downKeys.contains(input.keyCode)
        switch input.kind {
        case .down: downKeys.insert(input.keyCode)
        case .up: downKeys.remove(input.keyCode)
        case .modifiers: break
        }

        if input.kind == .down,
           input.keyCode == hotkey.keyCode,
           input.modifiers == hotkey.modifiers,
           !input.isRepeat, !wasDown, !waitingForHotkeyRelease {
            suppressedKeys.insert(input.keyCode)
            waitingForHotkeyRelease = true
            if state == .off, let frontmostPID = frontmostPID() {
                position = 0
                segmentIndex = 0
                segmentPosition = 0
                playingLanguage = .english
                waitingForPointerRelease = false
                targetPID = frontmostPID
                state = .arming
            } else {
                cancel()
                waitingForHotkeyRelease = true
            }
            return InputDecision(suppress: true, neutralizeModifiers: true)
        }

        let gating = waitingForHotkeyRelease
        let intercepting = state != .off || gating
        var result = InputDecision(suppress: intercepting)
        switch input.kind {
        case .modifiers:
            break
        case .up:
            if suppressedKeys.remove(input.keyCode) != nil { result.suppress = true }
        case .down:
            if suppressedKeys.contains(input.keyCode) { result.suppress = true }
            if intercepting { suppressedKeys.insert(input.keyCode) }
            if state == .playing, !gating, !input.isRepeat, !wasDown {
                result.action = takeAction()
                result.language = playingLanguage
            }
        }

        if gating, downKeys.isEmpty, input.modifiers.isEmpty {
            waitingForHotkeyRelease = false
            if state == .arming { state = segments[segmentIndex].actions.isEmpty ? .complete : .playing }
        }
        releasePointerGate(input.modifiers)
        return result
    }
}
