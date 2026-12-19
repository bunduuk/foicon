import AppKit

/// One saved custom icon.
struct IconBackup: Codable, Identifiable, Hashable {
    var id: String
    /// The folder the icon came from.
    var folder: String
    var date: Date
    var hash: String
    var hasFork: Bool
    /// Extended attribute names, saved as attr-<index>.bin in the same order.
    var attrs: [String]
}

/// Backups live in ~/Library/Application Support/foicon/Backups/<id>/ (or $FOICON_BACKUPS, used by the tests):
/// info.json, icon.rsrc (the Icon\r resource fork, byte for byte) and attr-<n>.bin.
enum Backups {
    static var root: URL {
        if let p = ProcessInfo.processInfo.environment["FOICON_BACKUPS"], !p.isEmpty { return URL(fileURLWithPath: p) }
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("foicon/Backups", isDirectory: true)
    }

    static func key(_ folder: URL) -> String { folder.standardizedFileURL.resolvingSymlinksInPath().path }

    static func all() -> [IconBackup] {
        let dirs = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
        let dec = JSONDecoder()
        return dirs.compactMap { d in
            (try? Data(contentsOf: d.appendingPathComponent("info.json"))).flatMap { try? dec.decode(IconBackup.self, from: $0) }
        }.sorted { $0.date > $1.date }
    }

    /// Backups of one folder, newest first.
    static func list(for folder: URL) -> [IconBackup] { all().filter { $0.folder == key(folder) } }

    /// Saves the folder's icon if it has one and this exact icon isn't saved for it already.
    @discardableResult
    static func save(_ st: FolderIcons.State, folder: URL) throws -> IconBackup? {
        guard st.hasAnything else { return nil }
        let hash = st.hash
        if list(for: folder).contains(where: { $0.hash == hash }) { return nil }
        let names = st.attrs.keys.sorted()
        let b = IconBackup(id: Self.newID(), folder: key(folder), date: Date(), hash: hash, hasFork: st.fork != nil, attrs: names)
        let dir = root.appendingPathComponent(b.id, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        if let fork = st.fork { try fork.write(to: dir.appendingPathComponent("icon.rsrc")) }
        for (i, n) in names.enumerated() { try st.attrs[n]!.write(to: dir.appendingPathComponent("attr-\(i).bin")) }
        let enc = JSONEncoder(); enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        try enc.encode(b).write(to: dir.appendingPathComponent("info.json"))   // written last: a backup without it is ignored
        return b
    }

    static func load(_ b: IconBackup) throws -> FolderIcons.State {
        let dir = root.appendingPathComponent(b.id, isDirectory: true)
        var st = FolderIcons.State()
        if b.hasFork { st.fork = try Data(contentsOf: dir.appendingPathComponent("icon.rsrc")); st.flagged = true }
        for (i, n) in b.attrs.enumerated() { st.attrs[n] = try Data(contentsOf: dir.appendingPathComponent("attr-\(i).bin")) }
        return st
    }

    static func image(_ b: IconBackup) -> NSImage? { (try? load(b))?.image }

    static func delete(_ b: IconBackup) throws {
        try FileManager.default.removeItem(at: root.appendingPathComponent(b.id, isDirectory: true))
    }

    static func folderURL(_ b: IconBackup) -> URL { root.appendingPathComponent(b.id, isDirectory: true) }

    private static func newID() -> String {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyyMMdd-HHmmss"
        return f.string(from: Date()) + "-" + UUID().uuidString.prefix(6).lowercased()
    }
}
