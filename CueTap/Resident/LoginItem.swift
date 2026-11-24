import Darwin
import Foundation

/// Start at login for a plain command-line tool: a LaunchAgent property list in the user's
/// LaunchAgents folder. Writing the file is the whole switch; launchd reads it at the next login,
/// so nothing is started or stopped behind the user's back in this session.
struct LoginItem {
    static let label = "com.cuetap.agent"

    enum State: Equatable {
        case off
        case on
        /// The file exists but would not start this executable at login.
        case stale(program: String, reason: String)
    }

    /// This process's executable with symbolic links resolved.
    let executable: URL
    /// What launchd is told to run: a path that survives an upgrade replacing the executable.
    let launchPath: URL
    let log: URL
    let url: URL

    init(executable: URL, paths: RuntimePaths, invoked: URL? = LoginItem.invokedPath()) {
        self.executable = executable.resolvingSymlinksInPath()
        launchPath = Self.stableLaunchPath(for: self.executable, invoked: invoked)
        log = paths.log
        url = paths.launchAgents.appendingPathComponent("\(Self.label).plist")
    }

    /// The path this process was started with, symbolic links left alone.
    static func invokedPath() -> URL? {
        var size: UInt32 = 0
        _ = _NSGetExecutablePath(nil, &size)
        var buffer = [CChar](repeating: 0, count: Int(size))
        guard _NSGetExecutablePath(&buffer, &size) == 0 else { return nil }
        return URL(fileURLWithPath: String(cString: buffer)).standardized
    }

    /// Homebrew keeps the executable in Cellar/<formula>/<version>/ and removes that directory on
    /// upgrade; only the links in bin/ and opt/ stay put. A link that leads to this executable is
    /// therefore preferred over the resolved path: the one the process was started through, or the
    /// ones Homebrew maintains.
    static func stableLaunchPath(for executable: URL, invoked: URL?) -> URL {
        let resolved = executable.resolvingSymlinksInPath()
        var candidates = [invoked].compactMap { $0 }
        let parts = resolved.pathComponents
        if let cellar = parts.lastIndex(of: "Cellar"), parts.count == cellar + 5, parts[cellar + 3] == "bin" {
            let prefix = parts[..<cellar].reduce(URL(fileURLWithPath: "/")) { $0.appendingPathComponent($1) }
            candidates.append(prefix.appendingPathComponent("bin").appendingPathComponent(parts[cellar + 4]))
            candidates.append(prefix.appendingPathComponent("opt").appendingPathComponent(parts[cellar + 1])
                .appendingPathComponent("bin").appendingPathComponent(parts[cellar + 4]))
        }
        for candidate in candidates where candidate.path != resolved.path
            && candidate.path.hasPrefix("/")
            && candidate.resolvingSymlinksInPath().path == resolved.path
            && FileManager.default.isExecutableFile(atPath: candidate.path) {
            return candidate
        }
        return resolved
    }

    private struct Entry {
        let program: String
        let runAtLoad: Bool
        var exists: Bool { FileManager.default.isExecutableFile(atPath: program) }
        func starts(_ executable: URL) -> Bool {
            URL(fileURLWithPath: program).resolvingSymlinksInPath().path == executable.path
        }
    }

    private func read() -> Entry? {
        guard let data = try? Data(contentsOf: url),
              let agent = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else { return nil }
        let program = (agent["ProgramArguments"] as? [String])?.first ?? (agent["Program"] as? String) ?? ""
        return Entry(program: program, runAtLoad: agent["RunAtLoad"] as? Bool ?? false)
    }

    var state: State {
        guard FileManager.default.fileExists(atPath: url.path) else { return .off }
        guard let entry = read(), !entry.program.isEmpty else {
            return .stale(program: "", reason: "cannot be read")
        }
        guard entry.exists else { return .stale(program: entry.program, reason: "no longer exists") }
        guard entry.starts(executable) else { return .stale(program: entry.program, reason: "is a different executable") }
        guard entry.runAtLoad else { return .stale(program: entry.program, reason: "is not set to run at login") }
        return .on
    }

    var isEnabled: Bool { state == .on }

    func setEnabled(_ enabled: Bool) throws {
        enabled ? try enable() : try disable()
    }

    /// Runs when the resident starts. A file that was switched on but names an executable an upgrade
    /// has removed, or reaches this one through a path the next upgrade will remove, is rewritten;
    /// a file for another executable, or one the user switched off by hand, is left alone.
    func repair() throws {
        guard let entry = read(), entry.runAtLoad, !entry.program.isEmpty,
              !entry.exists || entry.starts(executable) else { return }
        guard try Data(contentsOf: url) != propertyList() else { return }
        try enable()
    }

    private func propertyList() throws -> Data {
        let agent: [String: Any] = [
            "Label": Self.label,
            "ProgramArguments": [launchPath.path, "serve"],
            "RunAtLoad": true,
            "ProcessType": "Interactive",
            // launchd discards a job's output by default, and a resident that cannot start at login
            // has nowhere else to say why.
            "StandardOutPath": log.path,
            "StandardErrorPath": log.path,
        ]
        return try PropertyListSerialization.data(fromPropertyList: agent, format: .xml, options: 0)
    }

    private func enable() throws {
        let directory = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        // launchd creates the log file but not the folder it lives in.
        try FileManager.default.createDirectory(at: log.deletingLastPathComponent(), withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        try propertyList().write(to: url, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }

    private func disable() throws {
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        try FileManager.default.removeItem(at: url)
    }
}
