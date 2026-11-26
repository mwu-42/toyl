import Foundation

/// The copies of the list kept on the Mac, so nothing that goes wrong (a freeze, a bad edit, an
/// agent's mistake) costs more than a little: the file as it was before the last save but one
/// (toyl.backup.json, at most ten minutes old), one an hour for the last six hours (backups/hours/),
/// one a day for a week (backups/). `Disk` writes them as it saves; here they're found and put back.
enum Backups {
    static let hours = 6
    static let days = 7

    struct Copy {
        let url: URL
        /// When it was the list (when it was copied).
        let when: Date
        /// Its name in the list of them: "toyl.backup.json", "hours/toyl-2026-11-26-02", "toyl-2026-11-25".
        let name: String

        /// "today 2:14am", "yesterday 11pm", "nov 20 9:05am".
        func said(now: Date = Date()) -> String {
            let clock = DateFormatter()
            clock.locale = Locale(identifier: "en_US_POSIX")
            clock.dateFormat = "HH:mm"
            return Format.day(Day.today(when), now: now) + " " + Format.time(clock.string(from: when))
        }
    }

    /// Every copy there is, the latest first.
    static func all(in folder: URL = Paths.home) -> [Copy] {
        let files = FileManager.default
        var found: [Copy] = []
        func add(_ url: URL, _ name: String) {
            guard let when = (try? files.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date else { return }
            found.append(Copy(url: url, when: when, name: name))
        }
        add(folder.appendingPathComponent("toyl.backup.json"), "toyl.backup.json")
        add(beforeRestore(in: folder), "before-restore")
        for (place, prefix) in [(folder.appendingPathComponent("backups/hours"), "hours/"), (folder.appendingPathComponent("backups"), "")] {
            for file in ((try? files.contentsOfDirectory(atPath: place.path)) ?? []) where file.hasPrefix("toyl-") && file.hasSuffix(".json") {
                add(place.appendingPathComponent(file), prefix + String(file.dropLast(5)))
            }
        }
        return found.sorted { $0.when > $1.when }
    }

    /// One by its name, its number in `all` (1 the latest), or "latest".
    static func find(_ which: String, in folder: URL = Paths.home) -> Copy? {
        let copies = all(in: folder)
        let which = which.trimmingCharacters(in: .whitespaces)
        if which.isEmpty || which == "latest" { return copies.first }
        if let n = Int(which), n >= 1, n <= copies.count { return copies[n - 1] }
        let bare = which.hasSuffix(".json") && which != "toyl.backup.json" ? String(which.dropLast(5)) : which
        return copies.first { $0.name == bare || $0.name.hasSuffix("/" + bare) }
    }

    static func read(_ copy: Copy) -> Doc? { (try? Data(contentsOf: copy.url)).flatMap(Doc.init(data:)) }

    /// What's still to do in it, to tell one from another.
    static func toDo(_ copy: Copy) -> Int? { read(copy).map { Snapshot($0).tasks.filter { !$0.done }.count } }

    /// Where the list goes just before one's put back, so putting one back can be taken back too.
    static func beforeRestore(in folder: URL = Paths.home) -> URL {
        folder.appendingPathComponent("backups/before-restore.json")
    }

    /// Keeps the list as it is now in backups/before-restore.json.
    static func keepCurrent(_ disk: Disk) {
        guard let now = try? Data(contentsOf: disk.file) else { return }
        try? FileManager.default.createDirectory(at: disk.backups, withIntermediateDirectories: true)
        try? now.write(to: beforeRestore(in: disk.folder), options: .atomic)
    }
}
