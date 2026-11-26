import Foundation

/// Where toyl keeps things. Everything lives in one folder, so the app, its command line, its
/// MCP server and Oyl all work on the same file:
///
///     ~/Library/Application Support/toyl/
///         toyl.json        the list itself (tod's format, grown: see AGENTS.md)
///         toyl.md          the same list as Markdown, kept up to date, and editable
///         AGENTS.md        how an AI (or a person) reads and changes it
///         calendar.json    the coming weeks' events, as the app last saw them
///         toyl.backup.json the file as it was, at most ten minutes ago
///         backups/         a copy a day, for a month (`toyl backups`, `toyl restore`)
///         backups/hours/   a copy an hour, for two days
///
/// `TOYL_HOME` points somewhere else, for trying things out without touching the real list.
enum Paths {
    static var home: URL {
        if let custom = ProcessInfo.processInfo.environment["TOYL_HOME"], !custom.isEmpty {
            return URL(fileURLWithPath: (custom as NSString).expandingTildeInPath, isDirectory: true)
        }
        return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("toyl", isDirectory: true)
    }

    static var data: URL { home.appendingPathComponent("toyl.json") }
    static var backup: URL { home.appendingPathComponent("toyl.backup.json") }
    static var backups: URL { home.appendingPathComponent("backups", isDirectory: true) }
    static var markdown: URL { home.appendingPathComponent("toyl.md") }
    /// Where a freeze is written down (what the window was stuck on): ~/Library/Logs/toyl, or the
    /// `TOYL_HOME` folder's logs/.
    static var logs: URL {
        guard isReal else { return home.appendingPathComponent("logs", isDirectory: true) }
        return FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Logs/toyl", isDirectory: true)
    }
    /// What toyl last wrote into toyl.md (its hash, and which save of toyl.json it was made
    /// from), so an edit made there by someone else can be told from toyl's own.
    static var markdownStamp: URL { home.appendingPathComponent(".toyl.md.stamp") }
    static var calendar: URL { home.appendingPathComponent("calendar.json") }
    static var agents: URL { home.appendingPathComponent("AGENTS.md") }
    /// Pulling email: which inboxes, when last, and which messages have been looked at.
    static var mail: URL { home.appendingPathComponent("mail.json") }
    /// Canvas: whether it's on, its site, when it was last read, which assignments have been seen.
    static var canvas: URL { home.appendingPathComponent("canvas.json") }
    /// The class pull: when it last ran, and what it brought in.
    static var classes: URL { home.appendingPathComponent("classes.json") }

    /// Whether this is the real list, not a `TOYL_HOME` one (only the real one is linked into
    /// agents and found by Oyl).
    static var isReal: Bool { (ProcessInfo.processInfo.environment["TOYL_HOME"] ?? "").isEmpty }

    /// Where the window keeps its settings (which panels show, widths, sorts, folded headings): the
    /// app's own, except with `TOYL_HOME`, when it's a scratch set, emptied as each run starts, so
    /// trying things out (`__keys`, `__snapshot`) never changes how the real window opens.
    static let defaults: UserDefaults = {
        guard !isReal, let scratch = UserDefaults(suiteName: scratchSuite) else { return .standard }
        scratch.removePersistentDomain(forName: scratchSuite)
        // Gone again when the run ends.
        atexit { UserDefaults.standard.removePersistentDomain(forName: Paths.scratchSuite) }
        return scratch
    }()

    /// One for each scratch folder, so two runs at once (two `__keys`) don't share settings.
    static var scratchSuite: String {
        let home = ProcessInfo.processInfo.environment["TOYL_HOME"] ?? ""
        let hash = home.unicodeScalars.reduce(UInt64(1469598103934665603)) { ($0 ^ UInt64($1.value)) &* 1099511628211 }
        return "local.toyl.scratch." + String(hash, radix: 36)
    }

    /// The installed app (what Claude and the command line are pointed at).
    static var installedApp: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications/toyl.app")
    }

    /// The program to run for the command line and the MCP server: the installed app's, if
    /// there is one, else this one.
    static var program: URL {
        let installed = installedApp.appendingPathComponent("Contents/MacOS/toyl")
        if FileManager.default.isExecutableFile(atPath: installed.path) { return installed }
        return Bundle.main.executableURL ?? URL(fileURLWithPath: CommandLine.arguments[0]).resolvingSymlinksInPath()
    }

    /// Where the `toyl` command goes: ~/.local/bin, which the shell already looks in.
    static var commandLink: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".local/bin/toyl")
    }
}
