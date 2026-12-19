import AppKit
import CryptoKit

/// Reads and writes a folder's custom Finder icon.
///
/// A custom folder icon is stored as an invisible file named "Icon\r" inside the folder, whose resource fork
/// holds an 'icns' resource, plus the "has custom icon" flag in the folder's FinderInfo. Newer macOS versions can
/// also keep a Finder folder customisation in `com.apple.icon.folder…` extended attributes; those are backed up
/// and cleared too.
enum FolderIcons {
    static let iconFile = "Icon\r"
    static let finderInfo = "com.apple.FinderInfo"
    static let attrPrefix = "com.apple.icon.folder"

    struct State {
        var fork: Data?
        var attrs: [String: Data] = [:]
        var flagged = false
        var isCustom: Bool { (fork != nil && flagged) || !attrs.isEmpty }
        var hasAnything: Bool { fork != nil || !attrs.isEmpty }

        /// Identifies this exact icon, so the same icon is never backed up twice.
        var hash: String {
            var h = SHA256()
            if let fork { h.update(data: fork) }
            for k in attrs.keys.sorted() { h.update(data: Data(k.utf8)); h.update(data: attrs[k]!) }
            return h.finalize().map { String(format: "%02x", $0) }.joined()
        }

        /// The icon picture, read from the stored icns.
        var image: NSImage? {
            guard let fork, let icns = FolderIcons.icns(fromFork: fork) else { return nil }
            return NSImage(data: icns)
        }
    }

    enum Failure: LocalizedError {
        case notFolder(String), cannotWrite(String), finder(String)
        var errorDescription: String? {
            switch self {
            case .notFolder(let p): return "\(p) is not a folder."
            case .cannotWrite(let p): return "Foicon can't write to \(p). Check that the folder isn't locked and that Foicon has access to it in System Settings › Privacy & Security."
            case .finder(let p): return "macOS refused to change the icon of \(p)."
            }
        }
    }

    /// A plain folder (not an app or other package) that exists.
    static func isFolder(_ url: URL) -> Bool {
        let v = try? url.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey])
        return v?.isDirectory == true && v?.isPackage != true
    }

    static func state(of folder: URL) -> State {
        var st = State()
        let iconPath = folder.appendingPathComponent(iconFile).path
        if FileManager.default.fileExists(atPath: iconPath), let fork = Xattr.get(iconPath, XATTR_RESOURCEFORK_NAME), !fork.isEmpty {
            st.fork = fork
        }
        if let fi = Xattr.get(folder.path, finderInfo), fi.count > 8 { st.flagged = fi[fi.startIndex + 8] & 0x04 != 0 }
        for name in Xattr.list(folder.path) where name.hasPrefix(attrPrefix) {
            if let d = Xattr.get(folder.path, name) { st.attrs[name] = d }
        }
        return st
    }

    /// The icon the folder shows now: the custom one if there is one, otherwise the Finder's.
    static func currentImage(of folder: URL) -> NSImage {
        if let img = state(of: folder).image { return img }
        return NSWorkspace.shared.icon(forFile: folder.path)
    }

    /// Sets a new icon. The previous custom icon, if any, is backed up first.
    @discardableResult
    static func apply(_ image: NSImage, to folder: URL) throws -> IconBackup? {
        try check(folder)
        let before = state(of: folder)
        let backup = try Backups.save(before, folder: folder)
        removeAttrs(folder)
        guard NSWorkspace.shared.setIcon(Picture.squared(image), forFile: folder.path, options: []) else {
            try? write(before, to: folder)   // put the old icon back rather than leave the folder half changed
            throw Failure.finder(folder.path)
        }
        NSWorkspace.shared.noteFileSystemChanged(folder.path)
        return backup
    }

    /// Goes back to the default folder icon. The custom icon is backed up first.
    @discardableResult
    static func clear(_ folder: URL) throws -> IconBackup? {
        try check(folder)
        let backup = try Backups.save(state(of: folder), folder: folder)
        try wipe(folder)
        return backup
    }

    /// Puts a backed-up icon back, byte for byte. The icon it replaces is backed up first.
    /// If anything fails part way, the folder gets the icon it had before, not the default one.
    static func restore(_ b: IconBackup, to folder: URL) throws {
        try check(folder)
        let saved = try Backups.load(b)
        let before = state(of: folder)
        _ = try Backups.save(before, folder: folder)
        do {
            try write(saved, to: folder)
        } catch {
            try? write(before, to: folder)
            throw error
        }
    }

    /// Makes the folder's icon exactly `st`. Nothing is removed until the new Icon\r file is complete:
    /// it is built under a temporary name and then renamed into place in one step (the rename keeps its
    /// resource fork and Finder info).
    static func write(_ st: State, to folder: URL) throws {
        let path = folder.path
        let iconPath = folder.appendingPathComponent(iconFile).path
        if let fork = st.fork {
            let temp = folder.appendingPathComponent(".foicon-icon-\(UUID().uuidString)").path
            guard FileManager.default.createFile(atPath: temp, contents: Data()) else { throw Failure.cannotWrite(path) }
            do {
                try Xattr.set(temp, XATTR_RESOURCEFORK_NAME, fork)
                var fi = Data(count: 32)
                fi.replaceSubrange(0..<8, with: Array("iconMACS".utf8))   // type 'icon', creator 'MACS'
                fi[8] = 0x40                                               // invisible
                try Xattr.set(temp, finderInfo, fi)
                try testFailure("stage")
                guard rename(temp, iconPath) == 0 else { throw Failure.cannotWrite(path) }
            } catch {
                try? FileManager.default.removeItem(atPath: temp)
                throw error
            }
            try testFailure("swap")
            try setFlag(folder, on: true)
        }
        for (name, data) in st.attrs { try Xattr.set(path, name, data) }
        for name in Xattr.list(path) where name.hasPrefix(attrPrefix) && st.attrs[name] == nil { Xattr.remove(path, name) }
        if st.fork == nil {
            if FileManager.default.fileExists(atPath: iconPath) { try FileManager.default.removeItem(atPath: iconPath) }
            try setFlag(folder, on: false)
        }
        NSWorkspace.shared.noteFileSystemChanged(path)
    }

    /// For tools/test.sh only: `FOICON_TEST_FAIL=stage` or `=swap` makes the first write fail at that point,
    /// so the test can check that the folder keeps its old icon.
    private static var testFailUsed = false
    private static func testFailure(_ point: String) throws {
        guard !testFailUsed, ProcessInfo.processInfo.environment["FOICON_TEST_FAIL"] == point else { return }
        testFailUsed = true
        throw Failure.cannotWrite("(test failure at \(point))")
    }

    // MARK: Helpers

    private static func check(_ folder: URL) throws {
        guard isFolder(folder) else { throw Failure.notFolder(folder.path) }
        guard FileManager.default.isWritableFile(atPath: folder.path) else { throw Failure.cannotWrite(folder.path) }
    }

    private static func wipe(_ folder: URL) throws {
        _ = NSWorkspace.shared.setIcon(nil, forFile: folder.path, options: [])
        let iconPath = folder.appendingPathComponent(iconFile).path
        if FileManager.default.fileExists(atPath: iconPath) { try FileManager.default.removeItem(atPath: iconPath) }
        try setFlag(folder, on: false)
        removeAttrs(folder)
        NSWorkspace.shared.noteFileSystemChanged(folder.path)
    }

    private static func removeAttrs(_ folder: URL) {
        for name in Xattr.list(folder.path) where name.hasPrefix(attrPrefix) { Xattr.remove(folder.path, name) }
    }

    private static func setFlag(_ folder: URL, on: Bool) throws {
        var fi = Xattr.get(folder.path, finderInfo).map { Data($0) } ?? Data(count: 32)
        if fi.count < 32 { fi.append(Data(count: 32 - fi.count)) }
        let was = fi[8]
        fi[8] = on ? (was | 0x04) : (was & ~0x04)
        if fi == Data(count: 32) { Xattr.remove(folder.path, finderInfo); return }
        if fi[8] != was || Xattr.get(folder.path, finderInfo) == nil { try Xattr.set(folder.path, finderInfo, fi) }
    }

    /// The first resource in a resource fork: for an Icon\r file, the 'icns' data.
    static func icns(fromFork fork: Data) -> Data? {
        let d = Data(fork)
        func be32(_ o: Int) -> Int? {
            guard o >= 0, o + 4 <= d.count else { return nil }
            return d[o..<o + 4].reduce(0) { $0 << 8 | Int($1) }
        }
        guard let dataOff = be32(0), let len = be32(dataOff), len > 8, dataOff + 4 + len <= d.count else { return nil }
        let icns = d.subdata(in: dataOff + 4..<dataOff + 4 + len)
        return icns.prefix(4) == Data("icns".utf8) ? icns : nil
    }
}

/// Thin wrappers over the extended attribute calls.
enum Xattr {
    struct Failure: LocalizedError {
        let name: String, path: String, code: Int32
        var errorDescription: String? { "Couldn't write \(name) on \(path): \(String(cString: strerror(code)))" }
    }

    static func get(_ path: String, _ name: String) -> Data? {
        let n = getxattr(path, name, nil, 0, 0, XATTR_NOFOLLOW)
        guard n >= 0 else { return nil }
        var d = Data(count: n)
        let r = d.withUnsafeMutableBytes { getxattr(path, name, $0.baseAddress, n, 0, XATTR_NOFOLLOW) }
        return r >= 0 ? d.prefix(r) : nil
    }

    static func set(_ path: String, _ name: String, _ data: Data) throws {
        let r = data.withUnsafeBytes { setxattr(path, name, $0.baseAddress, data.count, 0, XATTR_NOFOLLOW) }
        if r != 0 { throw Failure(name: name, path: path, code: errno) }
    }

    static func remove(_ path: String, _ name: String) { removexattr(path, name, XATTR_NOFOLLOW) }

    static func list(_ path: String) -> [String] {
        let n = listxattr(path, nil, 0, XATTR_NOFOLLOW)
        guard n > 0 else { return [] }
        var buf = [CChar](repeating: 0, count: n)
        let r = listxattr(path, &buf, n, XATTR_NOFOLLOW)
        guard r > 0 else { return [] }
        return buf[0..<r].split(separator: 0).map { String(decoding: $0.map { UInt8(bitPattern: $0) }, as: UTF8.self) }
    }
}
