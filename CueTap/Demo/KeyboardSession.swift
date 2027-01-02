import AppKit
import Carbon
import CoreGraphics
import Foundation

enum SessionError: Error, CustomStringConvertible {
    case unavailable(String)
    var description: String {
        switch self { case .unavailable(let message): return message }
    }
}

/// Quartz adapter. Synthetic events use private state and a marker; physical input
/// remains separate from the flags delivered to the frontmost application.
final class KeyboardSession {
    static let eventMarker = KeyboardOutput.eventMarker
    private let controller: DemoController
    private let output = KeyboardOutput()
    private let inputSource: DemoInputSource
    private var tap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    /// Mouse buttons and drags go through a tap of their own, switched on only around a demo. An
    /// active tap makes the window server wait for this process on every event it covers, and an
    /// idle resident has no use for the pointer.
    private var pointerTap: CFMachPort?
    private var pointerSource: CFRunLoopSource?
    private var pointerTapEnabled = false
    private var recoveries: [TimeInterval] = []
    private var observer: NSObjectProtocol?
    private var watchdog: Timer?
    private var signalSources: [DispatchSourceSignal] = []
    private var advanceGesture = SegmentAdvanceGesture()
    private let completionLock = CompletionLock()
    private var leftButtonDown = false
    private var normalizeLeftRelease = false
    private var physicalFlags: CGEventFlags = []
    /// What went wrong, in the terms a person can act on. The words are in `failure`.
    enum FailureKind { case keyboard, inputSource }

    private(set) var failure: String?
    private(set) var failureKind: FailureKind?
    var onChange: (() -> Void)?
    /// True when the session ended by itself and not because someone asked.
    var onStop: ((_ failed: Bool) -> Void)?
    var state: DemoController.State { controller.state }
    var position: Int { controller.position }
    var canReconfigure: Bool { controller.canReconfigure && !leftButtonIsDown && Self.modifiers(physicalFlags).isEmpty }
    /// The same gate from what the taps have seen, without asking the system. The pointer tap is
    /// only ever switched off with the button up, so this is enough to notice a change.
    private var trackedReconfigure: Bool { controller.canReconfigure && !leftButtonDown && Self.modifiers(physicalFlags).isEmpty }
    private var leftButtonIsDown: Bool {
        // Nothing follows the button while the pointer tap is off, so ask.
        if pointerTap != nil, !pointerTapEnabled { return CGEventSource.buttonState(.combinedSessionState, button: .left) }
        return leftButtonDown
    }
    var segmentIndex: Int { controller.segmentIndex }
    var segmentPosition: Int { controller.segmentPosition }
    var segmentActionCount: Int { controller.segmentActionCount }
    var segmentName: String { controller.segmentName }

    init(actions: [DemoAction], hotkey: DemoHotkey = .default, inputSource: DemoInputSource = DemoInputSource()) {
        self.inputSource = inputSource
        controller = DemoController(actions: actions, hotkey: hotkey)
    }

    init(segments: [DemoSegment], hotkey: DemoHotkey = .default,
         advanceShortcut: SegmentAdvanceShortcut = .default, inputSource: DemoInputSource = DemoInputSource()) {
        self.inputSource = inputSource
        controller = DemoController(segments: segments, hotkey: hotkey)
        advanceGesture.shortcut = advanceShortcut
    }

    static func checkPermissions() throws {
        guard CGPreflightListenEventAccess(), CGPreflightPostEventAccess() else {
            throw SessionError.unavailable("Input Monitoring or Accessibility permission is missing. Authorize your terminal or cuetap in System Settings > Privacy & Security, then restart.")
        }
    }

    func run() throws {
        try start()
        defer { cleanUp() }
        CFRunLoopRun()
    }

    func start() throws {
        try Self.checkPermissions()
        let callback: CGEventTapCallBack = { proxy, type, event, context in
            guard let context else { return Unmanaged.passUnretained(event) }
            let session = Unmanaged<KeyboardSession>.fromOpaque(context).takeUnretainedValue()
            return session.receive(proxy: proxy, type: type, event: event)
        }
        func makeTap(_ types: [CGEventType], enabled: Bool) throws -> (CFMachPort, CFRunLoopSource) {
            let mask = types.reduce(CGEventMask(0)) { $0 | (CGEventMask(1) << $1.rawValue) }
            guard let tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap,
                                             options: .defaultTap, eventsOfInterest: mask,
                                             callback: callback,
                                             userInfo: Unmanaged.passUnretained(self).toOpaque()) else {
                throw SessionError.unavailable("Cannot install the keyboard event tap. Check Accessibility and Input Monitoring permissions.")
            }
            // A new tap starts enabled; switch it off before anything can queue up behind it.
            CGEvent.tapEnable(tap: tap, enable: enabled)
            guard let loopSource = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0) else {
                CFMachPortInvalidate(tap)
                throw SessionError.unavailable("Cannot create the keyboard run-loop source.")
            }
            return (tap, loopSource)
        }
        (tap, runLoopSource) = try makeTap([.keyDown, .keyUp, .flagsChanged], enabled: true)
        do { (pointerTap, pointerSource) = try makeTap([.leftMouseDown, .leftMouseUp, .leftMouseDragged], enabled: false) }
        catch {
            if let tap { CFMachPortInvalidate(tap) }
            tap = nil
            runLoopSource = nil
            throw error
        }
        pointerTapEnabled = false
        physicalFlags = CGEventSource.flagsState(.hidSystemState)
        output.notePassedFlags(physicalFlags)
        CFRunLoopAddSource(CFRunLoopGetMain(), runLoopSource, .commonModes)
        CFRunLoopAddSource(CFRunLoopGetMain(), pointerSource, .commonModes)

        observer = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] _ in self?.checkFrontmostApplication() }
        watchdog = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in
            guard let self, self.tap != nil else { return }
            if self.tapsAreDown {
                // The notice in the callback may not have been read yet; an idle resident gets the
                // same second chance here, and a demo in flight ends either way.
                guard self.controller.state == .off, self.recoverTaps() else {
                    self.stop(reason: "Keyboard monitoring stopped. Check permissions, then restart CueTap from its menu.")
                    return
                }
            }
            // A password field or the lock screen turned Secure Input on: the tap no longer sees keys,
            // so a running demo ends, while an idle resident just waits for the session to finish.
            if IsSecureEventInputEnabled(), self.controller.state != .off {
                try? self.stopDemo()
            }
            self.checkFrontmostApplication()
            guard self.failure == nil else { return }
            let previousState = self.controller.state
            self.completePendingSwitch()
            if previousState != self.controller.state { self.onChange?() }
            self.syncCompletionLock()
            self.syncPointerTap()
            do { try self.inputSource.synchronize(active: self.controller.state != .off, language: self.controller.language) }
            catch { self.stop(reason: "Input-source control failed. CueTap has stopped: \(error)", kind: .inputSource) }
        }
        RunLoop.main.add(watchdog!, forMode: .common)
        for number in [SIGINT, SIGTERM, SIGHUP] {
            signal(number, SIG_IGN)
            let signalSource = DispatchSource.makeSignalSource(signal: number, queue: .main)
            signalSource.setEventHandler { [weak self] in self?.stop() }
            signalSource.resume()
            signalSources.append(signalSource)
        }
    }

    func configure(actions: [DemoAction], hotkey: DemoHotkey) throws {
        try controller.configure(actions: actions, hotkey: hotkey)
        onChange?()
    }

    func configure(segments: [DemoSegment], hotkey: DemoHotkey, advanceShortcut: SegmentAdvanceShortcut) throws {
        guard canReconfigure else { throw ControlError("busy", "Stop the demo and release all keys and mouse buttons.") }
        try controller.configure(segments: segments, hotkey: hotkey)
        advanceGesture = SegmentAdvanceGesture(shortcut: advanceShortcut)
        onChange?()
    }

    func stopDemo() throws {
        controller.cancel()
        completionLock.cancel()
        advanceGesture.reset()
        output.synchronizeModifiers(CGEventSource.flagsState(.hidSystemState), proxy: nil)
        syncPointerTap()
        do { try inputSource.restore() }
        catch { stop(reason: String(describing: error), kind: .inputSource); throw error }
        onChange?()
    }

    /// The pointer tap runs while a demo is on, and stays until a button pressed during the demo
    /// has come back up, so the application never sees half of a click it was shown differently.
    private func syncPointerTap() {
        guard let pointerTap else { return }
        let wanted = controller.state != .off || leftButtonDown || normalizeLeftRelease
        guard wanted != pointerTapEnabled else { return }
        // The button may already be down when the demo starts; its release arrives through the tap.
        if wanted { leftButtonDown = CGEventSource.buttonState(.combinedSessionState, button: .left) }
        CGEvent.tapEnable(tap: pointerTap, enable: wanted)
        pointerTapEnabled = wanted
    }

    private var tapsAreDown: Bool {
        guard let tap else { return false }
        if !CGEvent.tapIsEnabled(tap: tap) { return true }
        if pointerTapEnabled, let pointerTap, !CGEvent.tapIsEnabled(tap: pointerTap) { return true }
        return false
    }

    /// The system switches a tap off when its callback answers late. That happens to a healthy
    /// resident when the machine stalls or wakes up, and says nothing about permissions, so an idle
    /// resident switches the tap back on instead of disappearing from the menu bar. A tap that will
    /// not come back, or keeps going down, is treated as gone: false tells the caller to stop.
    private func recoverTaps() -> Bool {
        guard let tap else { return false }
        guard tapsAreDown else { return true }
        let now = ProcessInfo.processInfo.systemUptime
        recoveries.removeAll { now - $0 > 60 }
        guard recoveries.count < 3, CGPreflightListenEventAccess(), CGPreflightPostEventAccess() else { return false }
        recoveries.append(now)
        CGEvent.tapEnable(tap: tap, enable: true)
        if pointerTapEnabled, let pointerTap { CGEvent.tapEnable(tap: pointerTap, enable: true) }
        guard !tapsAreDown else { return false }
        // Whatever was pressed or released in the meantime never arrived here.
        controller.resynchronize()
        physicalFlags = CGEventSource.flagsState(.hidSystemState)
        output.notePassedFlags(physicalFlags)
        FileHandle.standardError.write(Data("CueTap: the system paused the keyboard tap after a slow response; it is active again.\n".utf8))
        onChange?()
        return true
    }

    func receive(proxy: CGEventTapProxy?, type: CGEventType, event: CGEvent)
        -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            // Switching the pointer tap off here is reported the same way, as disabled by user
            // input, so the notice only counts when a tap that should be running is not.
            guard tapsAreDown else { return Unmanaged.passUnretained(event) }
            // Only a timeout while no demo is running is safe to recover from: mid-demo, keys have
            // been lost and the sequence can no longer be trusted.
            guard type == .tapDisabledByTimeout, controller.state == .off, recoverTaps() else {
                stop(reason: "The system disabled the keyboard tap. CueTap has stopped and will not resume automatically.")
                return Unmanaged.passUnretained(event)
            }
            return Unmanaged.passUnretained(event)
        }
        if event.getIntegerValueField(.eventSourceUserData) == Self.eventMarker {
            return Unmanaged.passUnretained(event)
        }
        if [.leftMouseDown, .leftMouseUp, .leftMouseDragged].contains(type) {
            return receivePointer(proxy: proxy, type: type, event: event)
        }
        let kind: KeyboardInput.Kind
        switch type {
        case .keyDown: kind = .down
        case .keyUp: kind = .up
        case .flagsChanged: kind = .modifiers
        default: return Unmanaged.passUnretained(event)
        }
        let previousState = controller.state
        let previousReconfigure = trackedReconfigure
        defer {
            syncPointerTap()
            if previousState != controller.state || previousReconfigure != trackedReconfigure { onChange?() }
        }
        physicalFlags = event.flags
        checkFrontmostApplication(proxy: proxy)
        guard failure == nil else { return Unmanaged.passUnretained(event) }
        // First, so that a key pressed right after the real Chinese/English key is not spent on the switch.
        completePendingSwitch()
        let input = KeyboardInput(kind: kind,
                                  keyCode: UInt16(event.getIntegerValueField(.keyboardEventKeycode)),
                                  modifiers: Self.modifiers(event.flags),
                                  isRepeat: event.getIntegerValueField(.keyboardEventAutorepeat) != 0)
        let result = controller.handle(input, frontmostPID: NSWorkspace.shared.frontmostApplication?.processIdentifier)
        if previousState == .off, controller.state == .arming, controller.usesChinese, !inputSource.hasPinyin {
            // Pinyin was removed after this configuration was selected. Leave the keyboard alone.
            FileHandle.standardError.write(Data("CueTap: the demo did not start because it types Chinese and the Pinyin - Simplified input source is not enabled.\n".utf8))
            try? stopDemo()
            return nil
        }
        syncCompletionLock()
        if result.neutralizeModifiers { output.synchronizeModifiers([], proxy: proxy) }
        do { try inputSource.synchronize(active: controller.state != .off, language: result.language ?? controller.language) }
        catch {
            stop(reason: "Input-source control failed. CueTap has stopped: \(error)")
            return result.suppress ? nil : Unmanaged.passUnretained(event)
        }
        if let action = result.action {
            do { try output.emit(action, proxy: proxy) }
            catch { stop(reason: "Failed to send a keyboard event. CueTap has exited.") }
        }
        if !result.suppress { output.notePassedFlags(event.flags) }
        return result.suppress ? nil : Unmanaged.passUnretained(event)
    }

    /// The Chinese/English key sends no key-down and the system changes the input source by itself, so the only
    /// sign of it is that the language the next step asks for is already in use.
    private func completePendingSwitch() {
        guard let language = controller.pendingSwitch, inputSource.isCurrent(language) else { return }
        controller.completePendingSwitch()
    }

    private func receivePointer(proxy: CGEventTapProxy?, type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        let previousReconfigure = trackedReconfigure
        defer {
            syncPointerTap()
            if previousReconfigure != trackedReconfigure { onChange?() }
        }
        physicalFlags = event.flags
        checkFrontmostApplication(proxy: proxy)
        let kind: SegmentAdvanceGesture.Event = type == .leftMouseDown ? .down : type == .leftMouseUp ? .up : .dragged
        if type == .leftMouseDown { leftButtonDown = true }
        if type == .leftMouseUp { leftButtonDown = false }
        let active = controller.state != .off
        if type == .leftMouseDown { normalizeLeftRelease = active }
        let shouldNormalize = active || normalizeLeftRelease
        let advance = advanceGesture.handle(kind, waiting: controller.state == .waiting,
                                            modifiers: Self.modifiers(physicalFlags),
                                            clickCount: Int(event.getIntegerValueField(.mouseEventClickState)))
        if shouldNormalize {
            // The editor must receive an ordinary positioning click, not Cmd-click navigation.
            output.synchronizeModifiers([], proxy: proxy)
            event.flags = []
        }
        if type == .leftMouseUp {
            normalizeLeftRelease = false
            if advance {
                controller.advanceSegment(frontmostPID: NSWorkspace.shared.frontmostApplication?.processIdentifier,
                                          modifiers: Self.modifiers(physicalFlags))
                onChange?()
            }
            if !active { output.synchronizeModifiers(physicalFlags, proxy: proxy) }
        }
        return Unmanaged.passUnretained(event)
    }

    /// The demo blocks the keyboard for CompletionLock.seconds after the last action, then ends itself.
    private func syncCompletionLock() {
        completionLock.sync(completed: controller.state == .complete) { [weak self] in
            guard let self, self.controller.state == .complete else { return }
            // stopDemo reports an input-source failure through stop(reason:) before it throws.
            try? self.stopDemo()
        }
    }

    private func checkFrontmostApplication(proxy: CGEventTapProxy? = nil) {
        // Off has no target application, so there is nothing to compare and no reason to ask.
        let previous = controller.state
        guard previous != .off else { return }
        controller.frontmostChanged(NSWorkspace.shared.frontmostApplication?.processIdentifier)
        guard controller.state == .off else { return }
        advanceGesture.reset()
        syncPointerTap()
        output.synchronizeModifiers(physicalFlags, proxy: proxy)
        do { try inputSource.restore() }
        catch { stop(reason: "\(error)", kind: .inputSource) }
        onChange?()
    }

    private static func modifiers(_ flags: CGEventFlags) -> KeyModifiers {
        var result: KeyModifiers = []
        if flags.contains(.maskCommand) { result.insert(.command) }
        if flags.contains(.maskShift) { result.insert(.shift) }
        if flags.contains(.maskAlternate) { result.insert(.option) }
        if flags.contains(.maskControl) { result.insert(.control) }
        if flags.contains(.maskSecondaryFn) { result.insert(.function) }
        return result
    }

    func stop(reason: String? = nil, kind: FailureKind = .keyboard) {
        if let reason { failure = reason; failureKind = kind }
        controller.cancel()
        completionLock.cancel()
        do { try inputSource.restore() }
        catch { failure = [failure, String(describing: error)].compactMap { $0 }.joined(separator: "\n") }
        output.synchronizeModifiers(CGEventSource.flagsState(.hidSystemState), proxy: nil)
        if let tap { CGEvent.tapEnable(tap: tap, enable: false) }
        if let pointerTap { CGEvent.tapEnable(tap: pointerTap, enable: false) }
        cleanUp()
        onChange?()
        if let onStop { onStop(reason != nil) } else { CFRunLoopStop(CFRunLoopGetMain()) }
    }

    private func cleanUp() {
        completionLock.cancel()
        do { try inputSource.restore() }
        catch { failure = [failure, String(describing: error)].compactMap { $0 }.joined(separator: "\n") }
        watchdog?.invalidate()
        if let observer { NSWorkspace.shared.notificationCenter.removeObserver(observer) }
        signalSources.forEach { $0.cancel() }
        // The process may outlive the session, and must still go when it is told to.
        if !signalSources.isEmpty { [SIGINT, SIGTERM, SIGHUP].forEach { signal($0, SIG_DFL) } }
        if let tap { CFMachPortInvalidate(tap) }
        if let runLoopSource { CFRunLoopRemoveSource(CFRunLoopGetMain(), runLoopSource, .commonModes) }
        if let pointerTap { CFMachPortInvalidate(pointerTap) }
        if let pointerSource { CFRunLoopRemoveSource(CFRunLoopGetMain(), pointerSource, .commonModes) }
        tap = nil
        runLoopSource = nil
        pointerTap = nil
        pointerSource = nil
        pointerTapEnabled = false
        observer = nil
        watchdog = nil
        signalSources.removeAll()
    }
}
