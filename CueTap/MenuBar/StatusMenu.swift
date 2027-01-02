import AppKit

/// The menu. Two pages in one native NSMenu: the demo and its configuration, and behind the gear
/// the settings. Lists unfold in place. All decisions are made elsewhere and come in through
/// `show`; what is clicked goes out through `Actions`.
@MainActor
final class StatusMenu: NSObject, NSMenuDelegate {
    struct State {
        var isActive = false
        var name = ""
        var segment = 1
        var segmentCount = 1
        var hotkey = ""
        var advance = ""
        var missing: [SetupStep] = []
        var failure: KeyboardSession.FailureKind?
        var areHintsOn = true
    }

    struct Actions {
        var configurations: () throws -> [ConfigurationInfo]
        var select: (String) -> ControlResponse
        var openFolder: () -> Void
        var loginEnabled: () -> Bool
        var setLogin: (Bool) -> Bool
        var setHints: (Bool) -> Void
        var perform: (SetupStep) -> Void
        var stop: () -> Void
        var restart: () -> Void
        var quit: () -> Void
        var opened: () -> Void
    }

    let menu = NSMenu()
    let trailing: CGFloat
    private(set) var rowWidth: CGFloat = MenuRowMetrics.minWidth
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let actions: Actions
    private var state = State()
    // Something the user just tried did not work. Gone when the menu closes.
    private var problem: MenuText?

    private var headerRow: HeaderRow!
    private let statusRow = InfoRow()
    private var stepRows: [SetupStep: StepRow] = [:]
    private var restartRow: SwitchRow!
    private var demoRow: SwitchRow!
    private var advanceRow: SwitchRow!
    private var configurationRow: DisclosureRow!
    private let folderItem = NSMenuItem(title: MenuText.openFolder.text, action: #selector(openFolder), keyEquivalent: "")
    private var choiceItems: [NSMenuItem] = []
    private var choiceRows: [ChoiceRow] = []
    private var backRow: BackRow!
    private var hintsRow: SwitchRow!
    private var loginRow: SwitchRow!
    private let versionRow = InfoRow(MenuText.version.text, value: ControlResponse.version, color: .labelColor)
    private let developerRow = InfoRow(MenuText.developer.text, value: "Pingan", color: .labelColor)
    private var headings: [InfoRow] = []
    private var dividers: [NSView] = []
    private var homeItems: [NSMenuItem] = []
    private var settingsItems: [NSMenuItem] = []
    private(set) var isSettingsPageOpen = false
    private var opensOnSettingsPage = false
    private var screenFrames = NSScreen.screens.map(\.frame)
    private var observer: NSObjectProtocol?

    var onOpenChange: (() -> Void)?
    private(set) var isOpen = false {
        didSet { onOpenChange?() }
    }
    var window: NSWindow? { (isSettingsPageOpen ? backRow.item : headerRow.item).view?.window }

    /// The part of the open menu that shows rows, without the arrows a long menu scrolls with.
    var visibleArea: CGRect {
        guard let window else { return .zero }
        guard let scroll = headerRow.item.view?.enclosingScrollView else { return window.frame }
        return window.convertToScreen(scroll.convert(scroll.bounds, to: nil))
    }

    init(actions: Actions) throws {
        self.actions = actions
        trailing = Self.trailingInset()
        guard let image = NSImage(systemSymbolName: "pointer.arrow.ipad.rays", accessibilityDescription: "CueTap") else {
            throw ControlError("missing_symbol", "The system symbol pointer.arrow.ipad.rays is unavailable.")
        }
        super.init()
        menu.autoenablesItems = false
        menu.delegate = self
        makeRows()
        arrange()
        statusItem.menu = menu
        statusItem.button?.image = Self.statusImage(image)
        statusItem.button?.setAccessibilityLabel("CueTap")
        // An open menu keeps the place it was given. When a display comes, goes or moves, that
        // place is somewhere else, and AppKit does not follow. So it closes. The Dock changing its
        // size is announced the same way and moves nothing.
        observer = NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                                          object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.closeIfScreensMoved() }
        }
        refresh()
    }

    private func closeIfScreensMoved() {
        let frames = NSScreen.screens.map(\.frame)
        guard frames != screenFrames else { return }
        screenFrames = frames
        menu.cancelTracking()
    }

    // MARK: - Rows

    private func makeRows() {
        headerRow = HeaderRow("CueTap", spoken: MenuText.settings.text) { [weak self] in self?.showPage(settings: true) }
        backRow = BackRow(MenuText.settings.text) { [weak self] in self?.showPage(settings: false) }
        for step in SetupStep.allCases {
            stepRows[step] = StepRow(Self.title(of: step).text, arrow: "arrow.up.forward") { [weak self] in
                self?.closeThen { $0.actions.perform(step) }
            }
        }
        restartRow = SwitchRow(MenuText.restart.text) { [weak self] in
            self?.closeThen { $0.actions.restart() }
        }
        demoRow = SwitchRow(MenuText.pressToStart.text) { [weak self] in self?.closeThen { $0.actions.stop() } }
        advanceRow = SwitchRow(MenuText.nextSegment.text) {}
        advanceRow.isClickable = false
        configurationRow = DisclosureRow(title: "", target: self, action: #selector(toggleList))
        hintsRow = SwitchRow(MenuText.arrowHints.text) { [weak self] in self?.toggleHints() }
        loginRow = SwitchRow(MenuText.launchAtLogin.text) { [weak self] in self?.toggleLogin() }
        // Return on the keyboard sends the action of the item, after the menu has closed.
        for (item, action) in [(headerRow.item, #selector(openSettingsPage)), (backRow.item, #selector(closeSettingsPage)),
                               (demoRow.item, #selector(stopDemo)), (restartRow.item, #selector(restart)),
                               (hintsRow.item, #selector(toggleHints)), (loginRow.item, #selector(toggleLogin))] {
            item.action = action
            item.target = self
        }
        for (step, row) in stepRows {
            row.item.action = #selector(performStep(_:))
            row.item.target = self
            row.item.representedObject = step.rawValue
        }
        folderItem.target = self
    }

    private func arrange() {
        let quitItem = NSMenuItem(title: MenuText.quit.text, action: #selector(quit), keyEquivalent: "")
        quitItem.target = self
        homeItems = [headerRow.item, statusRow.item] + SetupStep.allCases.compactMap { stepRows[$0]?.item } + [restartRow.item]
            + group(.demo) + [demoRow.item, advanceRow.item]
            + group(.configuration) + [configurationRow.item, folderItem]
            + [divider(), quitItem]
        settingsItems = [backRow.item, divider(), hintsRow.item, loginRow.item, divider(), versionRow.item, developerRow.item]
        homeItems.forEach(menu.addItem)
    }

    private func group(_ title: MenuText) -> [NSMenuItem] {
        let heading = InfoRow(title.text, height: MenuRowMetrics.headingHeight,
                              font: .systemFont(ofSize: NSFont.smallSystemFontSize, weight: .semibold), color: MenuRowMetrics.headingColor)
        headings.append(heading)
        return [divider(), heading.item]
    }

    private func divider() -> NSMenuItem {
        let item = NSMenuItem()
        let line = DividerRow()
        item.view = line
        dividers.append(line)
        return item
    }

    private static func title(of step: SetupStep) -> MenuText {
        switch step {
        case .inputMonitoring: return .allowInputMonitoring
        case .accessibility: return .allowAccessibility
        case .englishInput: return .addEnglishInput
        }
    }

    // MARK: - State

    func show(_ state: State) {
        let wasBusy = self.state.isActive
        self.state = state
        refresh()
        if isOpen, wasBusy != state.isActive, configurationRow.isExpanded { rebuildChoices() }
    }

    private func refresh() {
        // While the menu is open its width stays, or AppKit cuts titles off.
        if !isOpen { layoutRows() }
        defer { recheckPointer(in: window) }

        let message: MenuText? = problem ?? state.failure.map { $0 == .keyboard ? .keyboardFailure : .inputSourceFailure }
        if let message {
            statusRow.label.textColor = .systemRed
            statusRow.show(message.text, width: rowWidth)
        } else {
            statusRow.label.textColor = .labelColor
            statusRow.show(state.segmentCount > 1 ? MenuText.runningSegment.text(String(state.segment), String(state.segmentCount))
                                                  : MenuText.running.text, width: rowWidth)
        }
        statusRow.item.isHidden = message == nil && !state.isActive

        for (step, row) in stepRows {
            let position = state.missing.firstIndex(of: step)
            row.item.isHidden = position == nil
            row.show(number: position.map { $0 + 1 })
        }
        // With a permission missing, that is what has to be done, and a restart follows by itself.
        restartRow.item.isHidden = state.failure == nil || !state.missing.isEmpty

        demoRow.isClickable = state.isActive
        demoRow.show(title: (state.isActive ? MenuText.stopDemo : .pressToStart).text, keys: Self.symbols(state.hotkey))
        advanceRow.show(title: MenuText.nextSegment.text, keys: Self.symbols(state.advance))
        advanceRow.item.isHidden = state.segmentCount < 2
        configurationRow.title = clip(state.name, to: nameRoom)

        showSwitch(hintsRow, isOn: state.areHintsOn)
        showSwitch(loginRow, isOn: actions.loginEnabled())
    }

    private func showSwitch(_ row: SwitchRow, isOn: Bool) {
        row.show((isOn ? MenuText.on : .off).text, isOn: isOn)
    }

    private var nameRoom: CGFloat {
        rowWidth - trailing - MenuRowMetrics.disclosureSize - MenuRowMetrics.gap - MenuRowMetrics.titleInset - MenuRowMetrics.labelPadding
    }

    /// One width for all rows, as narrow as the fixed titles allow. Messages take two lines and
    /// names are cut, so neither makes the menu wider.
    private func layoutRows() {
        let end = MenuRowMetrics.endInset(trailing: trailing) + MenuRowMetrics.labelPadding
        func pair(_ title: MenuText, _ value: String) -> CGFloat {
            MenuRowMetrics.titleInset + width(of: title.text) + MenuRowMetrics.labelPadding + MenuRowMetrics.slack + width(of: value) + end
        }
        let steps = SetupStep.allCases.map(Self.title).map {
            StepRow.textInset + width(of: $0.text, font: StepRow.currentFont) + MenuRowMetrics.gap + MenuRowMetrics.disclosureSize + end
        }
        let pairs = [pair(.pressToStart, Self.symbols(state.hotkey)), pair(.stopDemo, Self.symbols(state.hotkey)),
                     pair(.nextSegment, Self.symbols(state.advance)), pair(.launchAtLogin, MenuText.off.text),
                     pair(.arrowHints, MenuText.off.text), pair(.developer, "Pingan")]
        let commands = [MenuText.openFolder, .restart, .quit].map { MenuRowMetrics.titleInset + width(of: $0.text) + trailing + MenuRowMetrics.slack }
        contentWidth = (steps + pairs + commands).max() ?? 0
        rowWidth = min(max(contentWidth, MenuRowMetrics.minWidth), MenuRowMetrics.maxWidth).rounded(.up)

        headerRow.layout(width: rowWidth)
        backRow.layout(width: rowWidth)
        stepRows.values.forEach { $0.layout(width: rowWidth, trailing: trailing) }
        [restartRow, demoRow, advanceRow, hintsRow, loginRow].forEach { $0?.layout(width: rowWidth, trailing: trailing) }
        configurationRow.layout(width: rowWidth, trailing: trailing)
        headings.forEach { $0.layout(width: rowWidth) }
        [versionRow, developerRow].forEach { $0.layout(width: rowWidth, trailing: trailing) }
        dividers.forEach { $0.frame = NSRect(x: 0, y: 0, width: rowWidth, height: DividerRow.height) }
    }
    private(set) var contentWidth: CGFloat = 0

    /// What to do next, and the row it is about. Nothing while a demo runs or something went wrong.
    var nextHint: (row: NSMenuItem, text: String, curve: HintCurve)? {
        guard state.areHintsOn, !isSettingsPageOpen, !state.isActive, state.failure == nil else { return nil }
        if let first = state.missing.first, let row = stepRows[first] { return (row.item, MenuText.hintSetup.text, .shallow) }
        return (demoRow.item, MenuText.hintStart.text, .waving)
    }

    // MARK: - Opening and closing

    func menuWillOpen(_ menu: NSMenu) {
        actions.opened()
        isOpen = true
        if opensOnSettingsPage {
            opensOnSettingsPage = false
            showPage(settings: true)
        }
    }

    /// The menu always starts on the first page with the list folded.
    func menuDidClose(_ menu: NSMenu) {
        isOpen = false
        problem = nil
        self.menu(menu, willHighlight: nil)
        fold()
        showPage(settings: false)
        refresh()
    }

    /// AppKit highlights standard items by itself, and no others.
    func menu(_ menu: NSMenu, willHighlight item: NSMenuItem?) {
        stepRows.values.forEach { $0.setHighlighted($0.item === item) }
        [restartRow, demoRow, hintsRow, loginRow].forEach { $0?.setHighlighted($0?.item === item) }
        configurationRow.setHighlighted(configurationRow.item === item)
        choiceRows.forEach { $0.setHighlighted($0.item === item) }
        backRow.setHighlighted(backRow.item === item)
    }

    /// AppKit only looks for the row to highlight when the pointer moves. When rows come or go
    /// under a resting pointer, the menu is told that the pointer is where it is. The event only
    /// goes into this app's own queue.
    private func recheckPointer(in window: NSWindow?) {
        guard isOpen, let window, window.frame.contains(NSEvent.mouseLocation),
              let event = NSEvent.mouseEvent(with: .mouseMoved, location: window.convertPoint(fromScreen: NSEvent.mouseLocation),
                                             modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                             windowNumber: window.windowNumber, context: nil,
                                             eventNumber: 0, clickCount: 0, pressure: 0) else { return }
        NSApp.postEvent(event, atStart: false)
    }

    /// Swaps the rows in place, so the menu stays where it is. Put in and taken out, not hidden:
    /// when a whole page of hidden items comes back, AppKit leaves the rows blank.
    private func showPage(settings: Bool) {
        guard settings != isSettingsPageOpen else { return }
        let shownIn = window
        menu(menu, willHighlight: nil)
        fold()
        isSettingsPageOpen = settings
        let (arriving, leaving) = settings ? (settingsItems, homeItems) : (homeItems, settingsItems)
        for (index, item) in arriving.enumerated() { menu.insertItem(item, at: index) }
        leaving.forEach(menu.removeItem)
        recheckPointer(in: shownIn)
    }

    /// Only the keyboard gets here, and by then the menu has closed. It comes back on the other page.
    @objc private func openSettingsPage() { reopen(onSettingsPage: true) }
    @objc private func closeSettingsPage() { reopen(onSettingsPage: false) }

    private func reopen(onSettingsPage: Bool) {
        opensOnSettingsPage = onSettingsPage
        RunLoop.main.perform(inModes: [.default]) { [weak self] in
            MainActor.assumeIsolated { _ = self?.statusItem.button?.accessibilityPerformPress() }
        }
    }

    /// A custom row does not close the menu by itself, and nothing else can come up before it has.
    private func closeThen(_ action: @escaping (StatusMenu) -> Void) {
        menu.cancelTracking()
        RunLoop.main.perform(inModes: [.default]) { [weak self] in
            MainActor.assumeIsolated { if let self { action(self) } }
        }
    }

    // MARK: - Configurations

    @objc private func toggleList() {
        configurationRow.setExpanded(!configurationRow.isExpanded)
        rebuildChoices()
        recheckPointer(in: window)
    }

    private func fold() {
        configurationRow.setExpanded(false)
        rebuildChoices()
    }

    private func rebuildChoices() {
        choiceItems.forEach { menu.removeItem($0) }
        choiceRows = []
        choiceItems = configurationRow.isExpanded ? makeChoices() : []
        // No dividers: one inserted into an open menu makes AppKit cut the titles around it.
        let index = menu.index(of: configurationRow.item) + 1
        for (offset, item) in choiceItems.enumerated() { menu.insertItem(item, at: index + offset) }
    }

    private func makeChoices() -> [NSMenuItem] {
        guard !state.isActive else { return [note(.stopToSwitch)] }
        guard let entries = try? actions.configurations() else { return [note(.cannotRead)] }
        guard !entries.isEmpty else { return [note(.noConfigurations)] }
        // The list stays inside the width the menu already has.
        let room = rowWidth - ChoiceRow.textInset - MenuRowMetrics.endInset(trailing: trailing) - MenuRowMetrics.iconColumn - MenuRowMetrics.labelPadding
        choiceRows = entries.map { entry in
            let row = ChoiceRow(clip(entry.name, to: room), spoken: entry.selected ? MenuText.selected.text(entry.name) : entry.name,
                                isUsable: entry.error == nil, isSelected: entry.selected, width: rowWidth, trailing: trailing) { [weak self] in
                self?.closeThen { $0.select(entry.id) }
            }
            row.item.action = #selector(selectConfiguration(_:))
            row.item.target = self
            row.item.representedObject = entry.id
            return row
        }
        return choiceRows.map(\.item)
    }

    private func note(_ text: MenuText) -> NSMenuItem {
        let item = NSMenuItem(title: text.text, action: nil, keyEquivalent: "")
        item.isEnabled = false
        return item
    }

    // MARK: - Actions

    @objc private func selectConfiguration(_ sender: NSMenuItem) {
        if let id = sender.representedObject as? String { select(id) }
    }

    private func select(_ id: String) {
        let response = actions.select(id)
        guard !response.ok else { return }
        FileHandle.standardError.write(Data("CueTap: \(response.message)\n".utf8))
        // The click has closed the menu. It comes back with the reason.
        RunLoop.main.perform(inModes: [.default]) { [weak self] in
            MainActor.assumeIsolated {
                self?.problem = .cannotSelect
                self?.refresh()
                _ = self?.statusItem.button?.accessibilityPerformPress()
            }
        }
    }

    @objc private func performStep(_ sender: NSMenuItem) {
        guard let step = (sender.representedObject as? String).flatMap(SetupStep.init) else { return }
        actions.perform(step)
    }

    @objc private func toggleLogin() {
        problem = actions.setLogin(!actions.loginEnabled()) ? nil : .cannotSetLogin
        refresh()
        // The message is on the first page.
        if problem != nil { showPage(settings: false) }
    }

    @objc private func toggleHints() { actions.setHints(!state.areHintsOn) }
    @objc private func openFolder() { actions.openFolder() }
    @objc private func stopDemo() { if state.isActive { actions.stop() } }
    @objc private func restart() { actions.restart() }
    @objc private func quit() { actions.quit() }

    func remove() {
        if let observer { NotificationCenter.default.removeObserver(observer) }
        menu.cancelTracking()
        NSStatusBar.system.removeStatusItem(statusItem)
    }
}
