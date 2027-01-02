import AppKit
import Carbon
import CoreGraphics

final class ResidentRuntime {
    private let paths: RuntimePaths
    private let executable: URL
    private var settings: RuntimeSettings
    private var script: DemoScript
    private var scriptURL: URL
    private let initialFile: DemoScript.File
    private let session: KeyboardSession
    private var server: LocalControl?
    private var menu: StatusMenu?
    private var hints: MenuHints?
    private var isQuitting = false
    private lazy var watch = PermissionWatch(executable: executable) { [weak self] in self?.restart() }

    init(options: CommandOptions, executable: URL, paths: RuntimePaths) throws {
        self.paths = paths
        self.executable = executable
        settings = try paths.read()
        let saved = settings.configurationPath.map { URL(fileURLWithPath: $0) }
        scriptURL = options.explicitScript ? options.scriptURL : saved ?? options.scriptURL
        // Only the untouched bundled example may fall back to the compiled-in copy; a chosen file
        // that has gone missing must still fail loudly instead of silently reverting to the example.
        initialFile = options.explicitScript || saved != nil
            ? try DemoScript.readFile(from: scriptURL)
            : try DemoScript.readBundledExample(at: scriptURL).file
        script = initialFile.script
        session = KeyboardSession(segments: script.segments, hotkey: try DemoHotkey(settings.hotkey),
                                  advanceShortcut: try SegmentAdvanceShortcut(settings.advanceShortcut))
    }

    static func permissions() -> PermissionStatus {
        PermissionStatus(listen: CGPreflightListenEventAccess(), post: CGPreflightPostEventAccess(),
                         secureInput: IsSecureEventInputEnabled(), englishInputSource: (try? SystemInputSourceAccess().englishID()) != nil,
                         pinyinInputSource: (try? SystemInputSourceAccess().pinyinID()) != nil)
    }

    func run() throws {
        // Reserve the control endpoint before creating any global keyboard interceptor.
        server = try LocalControl(name: paths.portName) { [weak self] request in
            guard let self else { return .failure(ControlError("shutting_down", "CueTap is shutting down.")) }
            return self.handle(request)
        }
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        // This also migrates a legacy external path and imports the bundled default once.
        let selection = try ConfigurationStore(paths: paths).select(initialFile, from: scriptURL, settings: settings)
        scriptURL = selection.url
        settings = selection.settings
        // An upgrade can leave Launch at Login naming an executable that is gone.
        do { try LoginItem(executable: executable, paths: paths).repair() }
        catch { Self.log("could not refresh Launch at Login: \(error)") }

        let actions = menuActions()
        let menu = try MainActor.assumeIsolated { try StatusMenu(actions: actions) }
        self.menu = menu
        session.onChange = { [weak self] in self?.refreshMenu() }
        session.onStop = { [weak self] failed in
            guard let self, failed, !self.isQuitting else { return Self.leave() }
            // Nothing is intercepted any more. The icon stays and says so, instead of vanishing.
            Self.log(self.session.failure ?? "the keyboard session ended")
            self.refreshMenu()
        }
        if missingSteps().contains(where: { $0 != .englishInput }) {
            Self.log("waiting for permissions; the menu bar item leads to them")
        } else {
            do { try session.start() }
            catch { session.stop(reason: String(describing: error)) }
        }
        let hints = MainActor.assumeIsolated { MenuHints(menu: menu) }
        self.hints = hints
        refreshMenu()
        print("Loaded: \(script.name), \(script.actions.count) actions.\nFile: \(scriptURL.path)")
        app.run()
        removeMenu()
        server = nil
    }

    private static func log(_ message: String) {
        FileHandle.standardError.write(Data("CueTap: \(message)\n".utf8))
    }

    private static func leave() {
        let app = NSApplication.shared
        app.stop(nil)
        if let event = NSEvent.otherEvent(with: .applicationDefined, location: .zero, modifierFlags: [], timestamp: 0,
                                          windowNumber: 0, context: nil, subtype: 0, data1: 0, data2: 0) {
            app.postEvent(event, atStart: true)
        }
    }

    private func quit() {
        isQuitting = true
        session.stop()
    }

    /// The same process starts over, which is the only way to be sure the system's new answer about
    /// permissions counts. The configuration in use is in the settings by now.
    private func restart() {
        guard !isQuitting, session.state == .off else { return }
        isQuitting = true
        session.onStop = nil
        session.onChange = nil
        session.stop()
        removeMenu()
        server = nil
        let path = LoginItem(executable: executable, paths: paths).launchPath.path
        var arguments: [UnsafeMutablePointer<CChar>?] = [strdup(path), strdup("serve"), nil]
        execv(path, &arguments)
        Self.log("could not restart: \(String(cString: strerror(errno)))")
        exit(1)
    }

    private func missingSteps() -> [SetupStep] { SetupStep.missing(in: Self.permissions()) }

    private func perform(_ step: SetupStep) {
        if step == .englishInput || settings.requestedPermissions.contains(step.rawValue) {
            step.openSystemSettings()
        } else {
            settings.requestedPermissions.append(step.rawValue)
            do { try paths.save(settings) } catch { Self.log("\(error)") }
        }
        step.request()
        if step != .englishInput { watch.start() }
    }

    private func menuActions() -> StatusMenu.Actions {
        StatusMenu.Actions(
            configurations: { [weak self] in
                guard let self else { return [] }
                return try ConfigurationStore(paths: self.paths).list(selectedPath: self.scriptURL.path)
            },
            select: { [weak self] id in
                guard let self else { return .failure(ControlError("shutting_down", "CueTap is shutting down.")) }
                do { return self.handle(ControlRequest(command: "config", configuration: try ConfigurationCommand(arguments: ["use", id]))) }
                catch { return .failure(error) }
            },
            openFolder: { [weak self] in
                guard let self else { return }
                NSWorkspace.shared.open(self.paths.configurations)
            },
            loginEnabled: { [weak self] in
                guard let self else { return false }
                return LoginItem(executable: self.executable, paths: self.paths).isEnabled
            },
            setLogin: { [weak self] enabled in
                guard let self else { return false }
                do { try LoginItem(executable: self.executable, paths: self.paths).setEnabled(enabled) }
                catch { Self.log("Launch at Login: \(error)"); return false }
                return true
            },
            setHints: { [weak self] enabled in
                guard let self else { return }
                self.settings.arrowHints = enabled
                do { try self.paths.save(self.settings) } catch { Self.log("\(error)") }
                self.refreshMenu()
            },
            perform: { [weak self] in self?.perform($0) },
            stop: { [weak self] in _ = self?.handle(ControlRequest(command: "stop")) },
            restart: { [weak self] in self?.restart() },
            quit: { [weak self] in self?.quit() },
            opened: { [weak self] in
                guard let self else { return }
                // Permissions change without notice, so they are looked at again each time.
                self.refreshMenu()
                if self.missingSteps().contains(where: { $0 != .englishInput }) { self.watch.ask() }
            })
    }

    private func refreshMenu() {
        let state = StatusMenu.State(
            isActive: session.state != .off, name: script.name,
            segment: session.segmentIndex + 1, segmentCount: script.segments.count,
            hotkey: settings.hotkey, advance: settings.advanceShortcut,
            missing: missingSteps(), failure: session.failureKind, areHintsOn: settings.arrowHints)
        MainActor.assumeIsolated {
            menu?.show(state)
            hints?.update()
        }
    }

    private func removeMenu() {
        MainActor.assumeIsolated { menu?.remove() }
        hints = nil
        menu = nil
    }

    private func status() -> RuntimeStatus {
        let permissions = Self.permissions()
        return RuntimeStatus(running: true, pid: ProcessInfo.processInfo.processIdentifier, executable: executable.path,
                             state: session.state == .off ? "off" : "on", phase: String(describing: session.state),
                             ready: permissions.ready && session.failure == nil, configurationName: script.name,
                             configurationPath: scriptURL.path,
                             configurationID: ConfigurationStore(paths: paths).id(for: scriptURL),
                             configurationDescription: script.description,
                             actionCount: script.actions.count,
                             position: session.position, hotkey: settings.hotkey, permissions: permissions,
                             advanceShortcut: settings.advanceShortcut, segmentCount: script.segments.count,
                             segmentIndex: session.segmentIndex + 1, segmentName: session.segmentName,
                             segmentPosition: session.segmentPosition, segmentActionCount: session.segmentActionCount, failure: session.failure)
    }

    /// Refuses a configuration this Mac cannot type before anything is saved or switched.
    private func select(_ url: URL, settings: RuntimeSettings) throws -> ConfigurationStore.Selection {
        let file = try DemoScript.readFile(from: url)
        try SystemInputSourceAccess().checkSupport(for: file.script)
        return try ConfigurationStore(paths: paths).select(file, from: url, settings: settings)
    }

    private func handle(_ request: ControlRequest) -> ControlResponse {
        do {
            switch request.command {
            case "status", "hotkeyGet", "advanceGet": break
            case "config":
                guard let command = request.configuration else { throw ControlError("invalid_request", "Missing configuration command.") }
                let store = ConfigurationStore(paths: paths)
                if [.list, .export].contains(command.operation) {
                    var response = try store.listOrExport(command, selectedPath: scriptURL.path)
                    response.status = status()
                    return response
                }
                guard session.canReconfigure else { throw ControlError("busy", "Stop the demo and release all keys before changing saved configurations.") }
                guard let selector = command.selector else { throw ControlError("invalid_request", "Missing configuration ID or name.") }
                let url = try store.resolve(selector)
                switch command.operation {
                case .use:
                    let selection = try select(url, settings: settings)
                    try session.configure(segments: selection.script.segments, hotkey: DemoHotkey(selection.settings.hotkey), advanceShortcut: SegmentAdvanceShortcut(selection.settings.advanceShortcut))
                    settings = selection.settings
                    script = selection.script
                    scriptURL = selection.url
                case .rename:
                    guard let name = command.value else { throw ControlError("invalid_request", "Missing configuration name.") }
                    let renamed = try store.rename(url, to: name)
                    if url.resolvingSymlinksInPath().path == scriptURL.resolvingSymlinksInPath().path {
                        try session.configure(segments: renamed.segments, hotkey: DemoHotkey(settings.hotkey), advanceShortcut: SegmentAdvanceShortcut(settings.advanceShortcut))
                        script = renamed
                    }
                case .remove: try store.remove(url, selectedPath: scriptURL.path)
                case .list, .export: break
                }
                refreshMenu()
                return ControlResponse(message: "Configuration \(command.operation.rawValue) completed.", status: status())
            case "load", "reload", "hotkeySet", "advanceSet":
                guard session.canReconfigure else { throw ControlError("busy", "Stop the demo and release all keys before changing the configuration or hotkey.") }
                var nextSettings = settings
                var nextScript = script
                var nextURL = scriptURL
                if request.command == "advanceSet" {
                    guard let value = request.value else { throw ControlError("invalid_request", "Missing advance shortcut.") }
                    nextSettings.advanceShortcut = try SegmentAdvanceShortcut(value).label
                    try paths.save(nextSettings)
                } else if request.command == "hotkeySet" {
                    guard let value = request.value else { throw ControlError("invalid_request", "Missing hotkey.") }
                    nextSettings.hotkey = try DemoHotkey(value).label
                    try paths.save(nextSettings)
                } else {
                    if request.command == "load" {
                        guard let value = request.value, value.hasPrefix("/") else { throw ControlError("invalid_request", "Configuration path must be absolute.") }
                        nextURL = URL(fileURLWithPath: value)
                    }
                    let selection = try select(nextURL, settings: nextSettings)
                    nextScript = selection.script
                    nextURL = selection.url
                    nextSettings = selection.settings
                }
                // All validation precedes persistence and mutation. This handler and the tap are serial.
                try session.configure(segments: nextScript.segments, hotkey: DemoHotkey(nextSettings.hotkey), advanceShortcut: SegmentAdvanceShortcut(nextSettings.advanceShortcut))
                settings = nextSettings
                script = nextScript
                scriptURL = nextURL
                refreshMenu()
            case "stop": try session.stopDemo()
            case "quit":
                // Reply before stopping AppKit's event loop.
                DispatchQueue.main.async { [weak self] in self?.quit() }
            default: throw ControlError("unknown_command", "Unknown control command.")
            }
            return ControlResponse(message: request.command == "quit" ? "Quit request accepted." : "Operation completed.", status: status())
        } catch { return .failure(error) }
    }
}
