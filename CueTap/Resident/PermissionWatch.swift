import Foundation

/// Notices that permissions have been granted while the resident is running. The answer a process
/// gets from the system can stay what it was at launch, so a short-lived copy is asked instead: it
/// counts as the same program.
final class PermissionWatch {
    private let executable: URL
    private let onGranted: () -> Void
    private var timer: Timer?
    private var isAsking = false

    init(executable: URL, onGranted: @escaping () -> Void) {
        self.executable = executable
        self.onGranted = onGranted
    }

    /// Looks every other second for five minutes, the time it takes to find the switch.
    func start() {
        timer?.invalidate()
        let end = Date().addingTimeInterval(300)
        let timer = Timer(timeInterval: 2, repeats: true) { [weak self] timer in
            if Date() > end { timer.invalidate() }
            self?.ask()
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func ask() {
        guard !isAsking else { return }
        isAsking = true
        DispatchQueue.global(qos: .utility).async { [weak self, executable] in
            let access = Self.permissions(reportedBy: executable)
            DispatchQueue.main.async {
                guard let self else { return }
                self.isAsking = false
                guard let access, access.listen, access.post else { return }
                self.timer?.invalidate()
                self.timer = nil
                self.onGranted()
            }
        }
    }

    private static func permissions(reportedBy executable: URL) -> PermissionStatus? {
        let process = Process()
        let output = Pipe()
        process.executableURL = executable
        process.arguments = ["check", "--json"]
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return nil }
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return (try? JSONDecoder().decode(ControlResponse.self, from: data))?.status?.permissions
    }

    deinit { timer?.invalidate() }
}
