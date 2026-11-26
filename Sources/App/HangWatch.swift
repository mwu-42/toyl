import AppKit
import Darwin

/// Keeps a frozen window from holding up your work. A thread of its own asks the main thread to
/// answer every second; when it hasn't for `limit` seconds (of the Mac being awake), toyl writes
/// down what the window was stuck on (~/Library/Logs/toyl/freeze-….txt), lets the save in hand
/// finish, and opens again as it was: in front if it was the app in use, else behind. Everything's
/// on the disk already (each change is saved as it's made, with backups), so only words still
/// being typed are lost. Two freezes in ten minutes and it stays shut, rather than go round.
final class HangWatch: @unchecked Sendable {
    static let reopenedKey = "freeze.reopened"

    let limit: Double
    /// For `toyl __hang`: everything but quitting and opening again.
    let dryRun: Bool
    private let disk: Disk
    private let lock = NSLock()
    /// When the main thread was asked (the Mac's uptime), while it hasn't answered.
    private var asked: Double?
    private(set) var log: URL?

    init(disk: Disk, limit: Double = 15, dryRun: Bool = false) {
        self.disk = disk
        self.limit = limit
        self.dryRun = dryRun
    }

    func start() {
        let thread = Thread { [self] in watch() }
        thread.name = "toyl.hangwatch"
        thread.qualityOfService = .utility
        thread.start()
    }

    var fired: Bool { lock.withLock { log != nil } }

    private func watch() {
        while true {
            Thread.sleep(forTimeInterval: 1)
            // Uptime stops while the Mac sleeps, so waking up isn't taken for a freeze.
            let now = ProcessInfo.processInfo.systemUptime
            let waiting: Double? = lock.withLock {
                if asked == nil { asked = now; return nil }
                return asked
            }
            guard let waiting else {
                DispatchQueue.main.async { [self] in lock.withLock { asked = nil } }
                continue
            }
            if now - waiting >= limit {
                frozen(for: now - waiting)
                return
            }
        }
    }

    private func frozen(for seconds: Double) {
        let files = FileManager.default
        try? files.createDirectory(at: Paths.logs, withIntermediateDirectories: true)
        let stamp = DateFormatter()
        stamp.locale = Locale(identifier: "en_US_POSIX")
        stamp.dateFormat = "yyyy-MM-dd-HHmmss"
        let log = Paths.logs.appendingPathComponent("freeze-\(stamp.string(from: Date())).txt")
        let pid = getpid()
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
        try? "toyl \(version), pid \(pid): the window didn't answer for \(Int(seconds))s\n\n".write(to: log, atomically: true, encoding: .utf8)
        // What it was stuck on (a second's look at every thread), after that line.
        let sample = Self.shell("/usr/bin/sample \(pid) 1 -mayDie -file \(Self.quoted(log.path + ".sample"))", wait: 30)
        if sample, let taken = try? Data(contentsOf: URL(fileURLWithPath: log.path + ".sample")),
           let handle = try? FileHandle(forWritingTo: log) {
            handle.seekToEndOfFile()
            handle.write(taken)
            try? handle.close()
        }
        try? files.removeItem(atPath: log.path + ".sample")
        let kept = ((try? files.contentsOfDirectory(atPath: Paths.logs.path)) ?? []).filter { $0.hasPrefix("freeze-") }.sorted()
        for name in kept.dropLast(10) { try? files.removeItem(at: Paths.logs.appendingPathComponent(name)) }
        lock.withLock { self.log = log }

        // The save in hand (on the disk's own queue) finishes first.
        let saved = DispatchSemaphore(value: 0)
        disk.queue.async { saved.signal() }
        _ = saved.wait(timeout: .now() + 5)

        let defaults = Paths.defaults
        let now = Date().timeIntervalSince1970
        let lately = (defaults.array(forKey: Self.reopenedKey) as? [Double] ?? []).filter { now - $0 < 600 }
        let reopen = lately.count < 2
        defaults.set(lately + [now], forKey: Self.reopenedKey)
        // Frozen with its window up: opened again with it up.
        defaults.set(true, forKey: "relaunch.windowOpen")
        defaults.synchronize()
        guard !dryRun else { return }
        if reopen {
            // Opened once this one's gone (another open while it's here would only find it frozen).
            let front = Self.output("/usr/bin/lsappinfo info -only bundleid \"$(/usr/bin/lsappinfo front)\"").contains("\"local.toyl\"")
            let app = Self.quoted(Bundle.main.bundleURL.path)
            _ = Self.shell("(while /bin/kill -0 \(pid) 2>/dev/null; do /bin/sleep 0.2; done; /usr/bin/open \(front ? "" : "-g ")\(app)) >/dev/null 2>&1 &", wait: 5)
        }
        _exit(0)
    }

    /// Runs a line in the shell; whether it finished (and well) in time.
    @discardableResult
    private static func shell(_ line: String, wait seconds: Double) -> Bool {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", line]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return false }
        let deadline = Date().addingTimeInterval(seconds)
        while process.isRunning, Date() < deadline { Thread.sleep(forTimeInterval: 0.1) }
        if process.isRunning { process.terminate(); return false }
        return process.terminationStatus == 0
    }

    private static func output(_ line: String) -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", line]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return "" }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return String(data: data, encoding: .utf8) ?? ""
    }

    private static func quoted(_ text: String) -> String { "'" + text.replacingOccurrences(of: "'", with: "'\\''") + "'" }

    // MARK: - toyl __hang

    /// `toyl __hang` (with `TOYL_HOME`): the watch tried on this process, the main thread kept busy
    /// past a short limit, then not. Never quits or opens anything.
    static func tryIt() -> Int32 {
        guard !Paths.isReal else {
            FileHandle.standardError.write(Data("toyl: __hang needs TOYL_HOME\n".utf8))
            return 2
        }
        var failed = 0
        func check(_ what: String, _ ok: Bool) {
            print((ok ? "✓ " : "✗ ") + what)
            if !ok { failed += 1 }
        }
        let calm = HangWatch(disk: Disk(), limit: 3, dryRun: true)
        calm.start()
        RunLoop.main.run(until: Date().addingTimeInterval(5))
        check("a main thread that answers isn't taken for a freeze", !calm.fired)

        let watch = HangWatch(disk: Disk(), limit: 2, dryRun: true)
        watch.start()
        Thread.sleep(forTimeInterval: 5)    // frozen
        let waited = Date().addingTimeInterval(30)
        while !watch.fired, Date() < waited { RunLoop.main.run(until: Date().addingTimeInterval(0.2)) }
        check("one that doesn't answer is", watch.fired)
        let written = watch.log.flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? ""
        check("…and what it was stuck on is written down", written.contains("didn't answer") && written.contains("tryIt"))
        check("…it's said once toyl's open again", (Paths.defaults.array(forKey: reopenedKey) as? [Double])?.isEmpty == false)
        print(failed == 0 ? "all good" : "\(failed) failed")
        return failed == 0 ? 0 : 1
    }
}
