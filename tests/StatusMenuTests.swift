import AppKit
import XCTest

/// The menu as it is built, without putting it on screen.
@MainActor
final class StatusMenuTests: XCTestCase {
    private var clicked: [String] = []
    private var isLoginOn = false
    private var loginWorks = true

    override func setUp() {
        super.setUp()
        _ = NSApplication.shared
        clicked = []
        isLoginOn = false
        loginWorks = true
    }

    override func tearDown() {
        MenuText.current = MenuText.language(for: Locale.preferredLanguages)
        super.tearDown()
    }

    private func makeMenu() throws -> StatusMenu {
        let menu = try StatusMenu(actions: StatusMenu.Actions(
            configurations: {
                [ConfigurationInfo(id: "a", name: "HTML Demo", description: "", path: "/a", actionCount: 1, selected: true),
                 ConfigurationInfo(id: "b", name: "Broken", description: "", path: "/b", actionCount: 0, selected: false, error: "bad")]
            },
            select: { self.clicked.append("select \($0)"); return ControlResponse(message: "") },
            openFolder: { self.clicked.append("folder") },
            loginEnabled: { self.isLoginOn },
            setLogin: { if self.loginWorks { self.isLoginOn = $0 }; return self.loginWorks },
            setHints: { self.clicked.append("hints \($0)") },
            perform: { self.clicked.append($0.rawValue) },
            stop: { self.clicked.append("stop") }, restart: { self.clicked.append("restart") },
            quit: { self.clicked.append("quit") }, opened: {}))
        addTeardownBlock { @MainActor in menu.remove() }
        return menu
    }

    private func state(active: Bool = false, segments: Int = 1, missing: [SetupStep] = [],
                       failure: KeyboardSession.FailureKind? = nil) -> StatusMenu.State {
        StatusMenu.State(isActive: active, name: "HTML Demo", segment: 1, segmentCount: segments, hotkey: "cmd+shift+r",
                         advance: "cmd+click", missing: missing, failure: failure, areHintsOn: true)
    }

    private func texts(_ menu: StatusMenu) -> [String] {
        menu.menu.items.filter { !$0.isHidden }.compactMap { item in
            guard let view = item.view else { return item.title }
            let labels = view.subviews.compactMap { ($0 as? NSTextField)?.stringValue }.filter { !$0.isEmpty }
            return labels.isEmpty ? nil : labels.joined(separator: " | ")
        }
    }

    private func press(_ text: String, in menu: StatusMenu) throws {
        let view = try XCTUnwrap(menu.menu.items.compactMap(\.view).first { view in
            view.subviews.contains { ($0 as? NSTextField)?.stringValue == text }
        })
        _ = view.accessibilityPerformPress()
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
    }

    func testReadyMenuIsShort() throws {
        MenuText.current = .english
        let menu = try makeMenu()
        menu.show(state())
        XCTAssertEqual(texts(menu), ["CueTap", "Demo", "Press to Start | ⇧⌘R", "Configuration", "HTML Demo", "Open Folder", "Quit CueTap"])
    }

    func testMissingPermissionsAreNumberedAndLeadSomewhere() throws {
        MenuText.current = .english
        let menu = try makeMenu()
        menu.show(state(missing: [.inputMonitoring, .accessibility], failure: .keyboard))
        let shown = texts(menu)
        XCTAssertTrue(shown.contains("Allow Input Monitoring") && shown.contains("Allow Accessibility"))
        XCTAssertFalse(shown.contains("Restart CueTap"), "granting the permission restarts by itself")
        try press("Allow Accessibility", in: menu)
        XCTAssertEqual(clicked, ["accessibility"])
        menu.show(state())
        XCTAssertFalse(texts(menu).contains("Allow Input Monitoring"))
    }

    func testFailureOffersARestart() throws {
        MenuText.current = .english
        let menu = try makeMenu()
        menu.show(state(failure: .inputSource))
        XCTAssertTrue(texts(menu).contains { $0.hasPrefix("The input source did not switch.") })
        XCTAssertNil(menu.nextHint)
        try press("Restart CueTap", in: menu)
        XCTAssertEqual(clicked, ["restart"])
    }

    func testOnlyARunningDemoCanBeStopped() throws {
        MenuText.current = .english
        let menu = try makeMenu()
        menu.show(state(segments: 3))
        try press("Press to Start", in: menu)
        XCTAssertEqual(clicked, [], "the demo starts with the shortcut, never from the menu")
        XCTAssertNotNil(menu.nextHint)
        menu.show(state(active: true, segments: 3))
        XCTAssertTrue(texts(menu).contains("Demo running, segment 1 of 3"))
        XCTAssertTrue(texts(menu).contains("Next Segment | ⌘ Click"))
        XCTAssertNil(menu.nextHint)
        try press("Stop Demo", in: menu)
        XCTAssertEqual(clicked, ["stop"])
    }

    func testListUnfoldsInPlaceAndFoldsWithTheMenu() throws {
        MenuText.current = .english
        let menu = try makeMenu()
        menu.show(state())
        let before = menu.menu.items.count
        try press("HTML Demo", in: menu)
        XCTAssertEqual(menu.menu.items.count, before + 2)
        let choices = menu.menu.items.filter { $0.action == NSSelectorFromString("selectConfiguration:") }
        XCTAssertEqual(choices.map(\.isEnabled), [true, false])
        XCTAssertTrue(choices.allSatisfy { $0.state == .off }, "a state image would push every title to the right")
        let checkmarks = choices.compactMap { $0.view?.subviews.compactMap { $0 as? NSImageView }.last?.isHidden }
        XCTAssertEqual(checkmarks, [false, true], "only the one in use is marked")
        for choice in choices { _ = choice.view?.accessibilityPerformPress() }
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        XCTAssertEqual(clicked, ["select a"], "a broken configuration cannot be chosen")
        menu.menuDidClose(menu.menu)
        XCTAssertEqual(menu.menu.items.count, before)
    }

    func testSettingsPageAndItsSwitches() throws {
        MenuText.current = .english
        let menu = try makeMenu()
        menu.show(state())
        try press("CueTap", in: menu)
        XCTAssertEqual(texts(menu), ["Settings", "Arrow Hints | On", "Launch at Login | Off", "Version | \(ControlResponse.version)", "Developer | Pingan"])
        try press("Launch at Login", in: menu)
        XCTAssertTrue(texts(menu).contains("Launch at Login | On"))
        try press("Arrow Hints", in: menu)
        XCTAssertEqual(clicked, ["hints false"])
        loginWorks = false
        try press("Launch at Login", in: menu)
        XCTAssertTrue(texts(menu).contains("Cannot change Launch at Login"))
    }

    /// Nothing may be cut off, and nothing may make the menu wider than its rows.
    func testEverythingFitsInEveryLanguage() throws {
        for language in MenuText.Language.allCases {
            MenuText.current = language
            let menu = try makeMenu()
            menu.show(state(active: true, segments: 3, missing: SetupStep.allCases, failure: .keyboard))
            XCTAssertLessThanOrEqual(menu.contentWidth, MenuRowMetrics.maxWidth, "\(language)")
            XCTAssertLessThanOrEqual(menu.menu.size.width, menu.rowWidth + 4, "\(language)")
            XCTAssertTrue(menu.menu.items.allSatisfy { $0.toolTip == nil && $0.keyEquivalent.isEmpty })
            for label in menu.menu.items.compactMap(\.view).flatMap(\.subviews).compactMap({ $0 as? NSTextField }) where label.maximumNumberOfLines != 2 {
                XCTAssertLessThanOrEqual(label.intrinsicContentSize.width, label.frame.width + 1, "\(language): \(label.stringValue)")
            }
        }
    }

    func testEveryTextIsTranslated() {
        for text in MenuText.allCases {
            let all = MenuText.Language.allCases.map(text.text(in:))
            XCTAssertFalse(all.contains(""), "\(text)")
            XCTAssertEqual(Set(all.map { $0.components(separatedBy: "%@").count }).count, 1, "\(text)")
        }
    }

    func testLanguageFollowsTheSystem() {
        XCTAssertEqual(MenuText.language(for: ["zh-Hant-TW", "en"]), .traditional)
        XCTAssertEqual(MenuText.language(for: ["zh-HK"]), .traditional)
        XCTAssertEqual(MenuText.language(for: ["zh-Hans-TW"]), .simplified)
        XCTAssertEqual(MenuText.language(for: ["fr-FR", "zh-CN"]), .simplified)
        XCTAssertEqual(MenuText.language(for: ["en-TW", "zh-Hant"]), .english)
        XCTAssertEqual(MenuText.language(for: ["fr-FR"]), .english)
    }

    func testSettingsFromEarlierVersionsStillLoad() throws {
        let old = try JSONDecoder().decode(RuntimeSettings.self, from: Data(#"{"hotkey":"cmd+shift+r"}"#.utf8))
        XCTAssertTrue(old.arrowHints)
        XCTAssertEqual(old.requestedPermissions, [])
    }
}
