import Foundation
import XCTest

final class LoginItemTests: XCTestCase {
    private var root: URL!
    private var paths: RuntimePaths { RuntimePaths(environment: ["CUETAP_HOME": root.appendingPathComponent("profile").path]) }

    override func setUpWithError() throws {
        // The temporary directory sits behind a symbolic link; resolve it so paths compare equal.
        root = FileManager.default.temporaryDirectory.resolvingSymlinksInPath()
            .appendingPathComponent("CueTap-login-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }
    override func tearDownWithError() throws { try FileManager.default.removeItem(at: root) }

    private func makeExecutable(_ relative: String) throws -> URL {
        let url = root.appendingPathComponent(relative)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        XCTAssertTrue(FileManager.default.createFile(atPath: url.path, contents: Data("#!/bin/sh\n".utf8),
                                                     attributes: [.posixPermissions: 0o755]))
        return url
    }

    private func link(_ relative: String, to target: URL) throws -> URL {
        let url = root.appendingPathComponent(relative)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: url, withDestinationURL: target)
        return url
    }

    private func agent(_ item: LoginItem) throws -> [String: Any] {
        try XCTUnwrap(PropertyListSerialization.propertyList(from: Data(contentsOf: item.url), format: nil) as? [String: Any])
    }

    private func write(program: String, runAtLoad: Bool, to item: LoginItem) throws {
        try FileManager.default.createDirectory(at: item.url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let agent: [String: Any] = ["Label": LoginItem.label, "ProgramArguments": [program, "serve"], "RunAtLoad": runAtLoad]
        try PropertyListSerialization.data(fromPropertyList: agent, format: .xml, options: 0).write(to: item.url)
    }

    func testAnOverriddenHomeKeepsItsOwnLaunchAgentsFolder() throws {
        XCTAssertEqual(paths.launchAgents.path, root.appendingPathComponent("profile/LaunchAgents").path)
        XCTAssertTrue(RuntimePaths(environment: [:]).launchAgents.path.hasSuffix("/Library/LaunchAgents"))
    }

    func testSwitchingOnWritesAnAgentThatLogsAndSwitchingOffRemovesIt() throws {
        let executable = try makeExecutable("tools/cuetap")
        let item = LoginItem(executable: executable, paths: paths, invoked: executable)
        XCTAssertEqual(item.state, .off)
        try item.setEnabled(true)
        XCTAssertEqual(item.state, .on)
        let written = try agent(item)
        XCTAssertEqual(written["ProgramArguments"] as? [String], [executable.path, "serve"])
        XCTAssertEqual(written["RunAtLoad"] as? Bool, true)
        XCTAssertEqual(written["StandardErrorPath"] as? String, paths.log.path)
        XCTAssertEqual(written["StandardOutPath"] as? String, paths.log.path)
        // launchd creates the log file itself but needs the folder to be there.
        XCTAssertTrue(FileManager.default.fileExists(atPath: paths.logDirectory.path))
        try item.setEnabled(false)
        XCTAssertEqual(item.state, .off)
        XCTAssertFalse(FileManager.default.fileExists(atPath: item.url.path))
    }

    func testHomebrewLayoutStartsThroughTheLinkThatSurvivesAnUpgrade() throws {
        let cellar = try makeExecutable("brew/Cellar/cuetap/0.5.0/bin/cuetap")
        let bin = try link("brew/bin/cuetap", to: cellar)
        // The resident is spawned with the resolved path, so only the layout reveals the link.
        let item = LoginItem(executable: cellar, paths: paths, invoked: cellar)
        XCTAssertEqual(item.launchPath.path, bin.path)
        try item.setEnabled(true)
        XCTAssertEqual(try agent(item)["ProgramArguments"] as? [String], [bin.path, "serve"])
        XCTAssertEqual(item.state, .on)
    }

    func testTheLinkTheProcessWasStartedThroughIsPreferred() throws {
        let real = try makeExecutable("releases/0.5.0/cuetap")
        let stable = try link("bin/cuetap", to: real)
        XCTAssertEqual(LoginItem(executable: real, paths: paths, invoked: stable).launchPath.path, stable.path)
        // A link that leads somewhere else is not a way to start this executable.
        let other = try makeExecutable("other/cuetap")
        let unrelated = try link("bin/other", to: other)
        XCTAssertEqual(LoginItem(executable: real, paths: paths, invoked: unrelated).launchPath.path, real.path)
    }

    func testAnAgentForARemovedExecutableIsStaleAndRepairedOnStart() throws {
        let cellar = try makeExecutable("brew/Cellar/cuetap/0.5.1/bin/cuetap")
        let bin = try link("brew/bin/cuetap", to: cellar)
        let item = LoginItem(executable: cellar, paths: paths, invoked: cellar)
        let removed = root.appendingPathComponent("brew/Cellar/cuetap/0.5.0/bin/cuetap").path
        try write(program: removed, runAtLoad: true, to: item)
        XCTAssertEqual(item.state, .stale(program: removed, reason: "no longer exists"))
        XCTAssertFalse(item.isEnabled)
        try item.repair()
        XCTAssertEqual(item.state, .on)
        XCTAssertEqual(try agent(item)["ProgramArguments"] as? [String], [bin.path, "serve"])
    }

    func testAnAgentWrittenWithTheVersionedPathMovesToTheStableOne() throws {
        let cellar = try makeExecutable("brew/Cellar/cuetap/0.5.1/bin/cuetap")
        let bin = try link("brew/bin/cuetap", to: cellar)
        let item = LoginItem(executable: cellar, paths: paths, invoked: cellar)
        try write(program: cellar.path, runAtLoad: true, to: item)
        XCTAssertEqual(item.state, .on)
        try item.repair()
        XCTAssertEqual(try agent(item)["ProgramArguments"] as? [String], [bin.path, "serve"])
        let repaired = try Data(contentsOf: item.url)
        try item.repair()
        XCTAssertEqual(try Data(contentsOf: item.url), repaired)
    }

    func testAnAgentForAnotherExecutableOrSwitchedOffByHandIsLeftAlone() throws {
        let executable = try makeExecutable("tools/cuetap")
        let other = try makeExecutable("elsewhere/cuetap")
        let item = LoginItem(executable: executable, paths: paths, invoked: executable)
        try write(program: other.path, runAtLoad: true, to: item)
        XCTAssertEqual(item.state, .stale(program: other.path, reason: "is a different executable"))
        var before = try Data(contentsOf: item.url)
        try item.repair()
        XCTAssertEqual(try Data(contentsOf: item.url), before)

        try write(program: executable.path, runAtLoad: false, to: item)
        XCTAssertEqual(item.state, .stale(program: executable.path, reason: "is not set to run at login"))
        before = try Data(contentsOf: item.url)
        try item.repair()
        XCTAssertEqual(try Data(contentsOf: item.url), before)

        // The menu shows Off for a stale agent, so choosing the row rewrites it for this executable.
        try item.setEnabled(true)
        XCTAssertEqual(item.state, .on)
    }

    func testDoctorReportsAStaleAgentWithoutChangingIt() throws {
        let executable = try makeExecutable("tools/cuetap")
        let item = LoginItem(executable: executable, paths: paths, invoked: executable)
        let ready = PermissionStatus(listen: true, post: true, secureInput: false, englishInputSource: true)
        let absent: () throws -> ControlResponse = { throw ControlError("not_running", "Not running.") }
        var result = Doctor(executable: executable, paths: paths, permissions: { ready }, queryResident: absent, loginItem: item).run()
        XCTAssertFalse(result.diagnostics?.findings.contains { $0.id == "login_item" } == true)

        let removed = root.appendingPathComponent("gone/cuetap").path
        try write(program: removed, runAtLoad: true, to: item)
        let before = try Data(contentsOf: item.url)
        result = Doctor(executable: executable, paths: paths, permissions: { ready }, queryResident: absent, loginItem: item).run()
        XCTAssertTrue(result.ok)
        let finding = try XCTUnwrap(result.diagnostics?.findings.first { $0.id == "login_item" })
        XCTAssertEqual(finding.severity, "warning")
        XCTAssertTrue(finding.message.contains(removed))
        XCTAssertNotNil(finding.suggestion)
        XCTAssertEqual(try Data(contentsOf: item.url), before)

        try item.setEnabled(true)
        result = Doctor(executable: executable, paths: paths, permissions: { ready }, queryResident: absent, loginItem: item).run()
        XCTAssertEqual(result.diagnostics?.findings.first { $0.id == "login_item" }?.severity, "pass")
    }
}
