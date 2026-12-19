import SwiftUI
import AppKit
import UniformTypeIdentifiers

struct FoiconApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate
    @StateObject private var model = AppModel()

    var body: some Scene {
        Window("Foicon", id: "main") {
            ContentView().environmentObject(model)
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentSize)
        .commands {
            CommandGroup(after: .appInfo) { UpdateMenu(model: model) }
            CommandGroup(replacing: .newItem) {
                Button("New Icon") { model.startNew() }.keyboardShortcut("n")
                Button("Choose Folder…") { model.chooseFolder() }.keyboardShortcut("o")
                Button("Choose Image…") { model.chooseImage() }.keyboardShortcut("o", modifiers: [.command, .shift])
                Divider()
                Button("Save Icon as PNG…") { model.exportPNG() }.keyboardShortcut("s")
            }
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) { Updater.shared.start() }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
    func applicationWillTerminate(_ notification: Notification) { Updater.shared.installOnQuit() }
}

@MainActor
final class AppModel: ObservableObject {
    enum Source: String, CaseIterable, Identifiable {
        case generate = "Generate", image = "Image"
        var id: String { rawValue }
    }
    struct Note: Equatable { var text: String; var isError = false }
    /// The pages in the sidebar.
    enum Page: String, CaseIterable, Identifiable {
        case create, image, backups
        var id: String { rawValue }
        var title: String { self == .create ? "Create" : self == .image ? "Your image" : "Backups" }
        var symbol: String { self == .create ? "wand.and.stars" : self == .image ? "photo.on.rectangle" : "clock.arrow.circlepath" }
    }

    @Published var page: Page = .create {
        didSet {
            if page == .create && source != .generate { source = .generate }
            if page == .image && source != .image { source = .image }
        }
    }

    @Published var folder: URL? { didSet { applied = false; refreshFolder() } }
    /// The icon shown is on the folder now: the sidebar offers to start another one.
    @Published private(set) var applied = false
    @Published private(set) var folderIcon: NSImage?
    @Published private(set) var hasCustomIcon = false
    @Published private(set) var backups: [IconBackup] = []
    @Published private(set) var backupImages: [String: NSImage] = [:]

    @Published var source: Source = .generate { didSet { schedulePreview() } }
    @Published var theme: FolderTheme = Presets.named("paint") ?? Presets.all[0] {
        didSet { if theme != oldValue { applied = false }; schedulePreview(); if theme.imagePath != palettePath { updatePicturePalette() } }
    }
    /// Colours taken from the picture in `theme.imagePath`, offered next to the picture picker.
    @Published private(set) var picturePalette: Palette?
    private var palettePath = ""
    /// A finished image to use as the whole icon (the "Image" source).
    @Published var imageURL: URL? { didSet { applied = false; readPicture() } }
    /// How that image becomes an icon. Foicon picks the best way itself; the user can pick another.
    @Published var pictureUse: PictureUse = .cover { didSet { if pictureUse != oldValue { applied = false; schedulePreview() } } }
    /// The illustration style for "Turn into art".
    @Published var artLook: ArtLook = .night { didSet { if artLook != oldValue { applied = false; schedulePreview() } } }
    /// What Foicon decided for this image, and whether it has a logo that can be lifted out.
    @Published private(set) var pictureBest: PictureUse?
    @Published private(set) var pictureHasLogo = false

    @Published private(set) var preview: NSImage?
    /// Gallery thumbnails, by preset id.
    @Published private(set) var thumbs: [String: NSImage] = [:]
    /// The current icon drawn in each style, for the Style picker.
    @Published private(set) var styleThumbs: [FolderStyle: NSImage] = [:]
    /// Create shows the gallery; Customise swaps in the editor.
    @Published var customising = false
    /// Shown as a toast for a few seconds.
    @Published var note: Note? {
        didSet {
            noteTask?.cancel()
            guard let n = note else { return }
            noteTask = Task { [weak self] in
                try? await Task.sleep(nanoseconds: n.isError ? 7_000_000_000 : 4_000_000_000)
                if !Task.isCancelled, self?.note == n { self?.note = nil }
            }
        }
    }

    private var renderTask: Task<Void, Never>?
    private var styleTask: Task<Void, Never>?
    private var noteTask: Task<Void, Never>?

    init() {
        schedulePreview()
        Task {
            let all = Presets.all
            for t in all {
                let id = t.id
                let cg = await Task.detached(priority: .utility) { FolderArt.cgImage(t, size: 200) }.value
                if let cg { thumbs[id] = NSImage(cgImage: cg, size: NSSize(width: 200, height: 200)) }
            }
        }
    }

    // MARK: Preview

    func schedulePreview() {
        renderTask?.cancel()
        let t = theme, src = source, url = imageURL, use = pictureUse, look = artLook
        renderTask = Task {
            try? await Task.sleep(nanoseconds: 40_000_000)
            if Task.isCancelled { return }
            if src == .image && (url == nil || use == .asIs) {
                preview = url.flatMap { NSImage(contentsOf: $0) }.map(Picture.squared); return
            }
            let cg = await Task.detached(priority: .userInitiated) {
                FolderArt.cgImage(src == .image ? Picture.theme(url!.path, use: use, art: look) : t, size: 512)
            }.value
            if Task.isCancelled { return }
            preview = cg.map { NSImage(cgImage: $0, size: NSSize(width: 512, height: 512)) }
        }
        scheduleStyleThumbs()
    }

    /// Redraws the Style picker's tiles: this icon in every style. Only while customising.
    func scheduleStyleThumbs() {
        styleTask?.cancel()
        guard customising, source == .generate else { return }
        let t = theme
        styleTask = Task {
            try? await Task.sleep(nanoseconds: 250_000_000)
            for style in FolderStyle.allCases {
                if Task.isCancelled { return }
                var v = t; v.style = style
                let cg = await Task.detached(priority: .utility) { FolderArt.cgImage(v, size: 128) }.value
                if Task.isCancelled { return }
                if let cg { styleThumbs[style] = NSImage(cgImage: cg, size: NSSize(width: 128, height: 128)) }
            }
        }
    }

    /// The full-size icon that Apply will use.
    func finalImage() -> NSImage? {
        switch source {
        case .generate: return FolderArt.image(theme, size: 1024)
        case .image:
            guard let u = imageURL else { return nil }
            return pictureUse == .asIs ? NSImage(contentsOf: u).map(Picture.squared) : FolderArt.image(Picture.theme(u.path, use: pictureUse, art: artLook), size: 1024)
        }
    }

    var canApply: Bool { folder != nil && (source == .generate || imageURL != nil) }

    func usePreset(_ p: FolderTheme) {
        var t = p
        page = .create
        // keep the user's own picture
        if !theme.imagePath.isEmpty { t.imagePath = theme.imagePath; t.art = theme.art }
        if theme.peek == .image && t.style != .art { t.peek = .image }
        theme = t
        if t.style == .art && t.imagePath.isEmpty { chooseImage() }
    }

    /// Looks at a new image and picks the best way to make an icon from it.
    private func readPicture() {
        pictureBest = nil; pictureHasLogo = false
        guard let url = imageURL else { schedulePreview(); return }
        Task {
            let found = await Task.detached(priority: .userInitiated) { Picture.at(url.path).map { ($0.best, $0.cutout != nil && $0.best != .asIs) } }.value
            guard imageURL == url else { return }
            guard let found else { imageURL = nil; note = Note(text: "\(url.lastPathComponent) can't be read as a picture.", isError: true); return }
            pictureBest = found.0; pictureHasLogo = found.1
            pictureUse = found.0
            schedulePreview()
        }
    }

    /// Carries the icon made from the image over to Design your own.
    func designFromPicture() {
        guard let u = imageURL else { return }
        theme = Picture.theme(u.path, use: pictureUse == .asIs ? .logo : pictureUse, art: artLook)
        page = .create
        setCustomising(true)
    }

    func updatePicturePalette() {
        let path = theme.imagePath
        palettePath = path
        guard !path.isEmpty else { picturePalette = nil; return }
        Task {
            let p = await Task.detached(priority: .userInitiated) { Picture.at(path)?.logoPalette ?? Palette.from(imageAt: path) }.value
            if theme.imagePath == path { picturePalette = p }
        }
    }

    /// Draws the picture as an illustration (nil: as it is), with folder colours to suit.
    func useArt(_ look: ArtLook?) {
        var t = theme
        t.art = look
        if let p = look?.palette ?? (look == nil ? picturePalette : nil) { t = t.with(p) }
        theme = t
    }

    /// Clears the folder, the picture and the design, ready for the next icon.
    func startNew() {
        imageURL = nil
        theme = Presets.named("paint") ?? Presets.all[0]
        artLook = .night
        customising = false
        folder = nil
        note = nil
        page = .create
    }

    /// There's something to clear.
    var canStartNew: Bool { folder != nil || imageURL != nil || customising || theme != Presets.named("paint") }

    func usePalette(_ p: Palette) { theme = theme.with(p) }
    func isPalette(_ p: Palette) -> Bool { theme.front == p.front && theme.back == p.back }

    func setCustomising(_ on: Bool) {
        customising = on
        scheduleStyleThumbs()
    }

    // MARK: Folder actions

    func refreshFolder() {
        guard let folder else { folderIcon = nil; hasCustomIcon = false; backups = []; backupImages = [:]; return }
        let st = FolderIcons.state(of: folder)
        hasCustomIcon = st.isCustom
        folderIcon = st.image ?? NSWorkspace.shared.icon(forFile: folder.path)
        backups = Backups.list(for: folder)
        var imgs: [String: NSImage] = [:]
        for b in backups { imgs[b.id] = Backups.image(b) }
        backupImages = imgs
    }

    func apply() {
        guard let folder else { return }
        guard let img = finalImage() else { note = Note(text: "That image can't be read.", isError: true); return }
        run("New icon set on \(folder.lastPathComponent).", isApply: true) { try FolderIcons.apply(img, to: folder) }
    }

    func clear() {
        guard let folder else { return }
        run("\(folder.lastPathComponent) has the default icon again.") { try FolderIcons.clear(folder) }
    }

    func restore(_ backup: IconBackup) {
        guard let folder else { return }
        run("Icon from \(backup.date.formatted(date: .abbreviated, time: .shortened)) restored.") {
            try FolderIcons.restore(backup, to: folder); return nil
        }
    }

    func deleteBackup(_ backup: IconBackup) {
        do { try Backups.delete(backup); refreshFolder() }
        catch { note = Note(text: error.localizedDescription, isError: true) }
    }

    func showBackups() {
        let url = backups.first.map(Backups.folderURL) ?? Backups.root
        if backups.isEmpty { NSWorkspace.shared.open(url) } else { NSWorkspace.shared.activateFileViewerSelecting([url]) }
    }

    private func run(_ done: String, isApply: Bool = false, _ work: () throws -> IconBackup?) {
        do {
            let backedUp = try work() != nil
            refreshFolder()
            applied = isApply
            note = Note(text: done + (backedUp ? " The old icon is backed up." : ""))
        } catch {
            refreshFolder()
            note = Note(text: error.localizedDescription, isError: true)
        }
    }

    // MARK: Picking and dropping

    func chooseFolder() {
        let p = NSOpenPanel()
        p.canChooseDirectories = true; p.canChooseFiles = false; p.allowsMultipleSelection = false
        p.prompt = "Choose"; p.message = "Choose the folder whose icon you want to change."
        if p.runModal() == .OK, let u = p.url { setFolder(u) }
    }

    func chooseImage() {
        let p = NSOpenPanel()
        p.canChooseDirectories = false; p.canChooseFiles = true; p.allowedContentTypes = [.image]
        p.prompt = "Use Image"
        if p.runModal() == .OK, let u = p.url { useImage(u) }
    }

    /// An image as the whole icon (Image source), or inside the folder (Generate source with Peek = Image).
    func useImage(_ u: URL) {
        if page == .create && (theme.peek == .image || theme.style == .art) { theme.imagePath = u.path } else { imageURL = u; page = .image }
    }

    func setFolder(_ u: URL) {
        guard FolderIcons.isFolder(u) else {
            note = Note(text: "\(u.lastPathComponent) is not a folder. Apps and other packages can't be changed.", isError: true)
            return
        }
        folder = u
        note = nil
    }

    func exportPNG() {
        guard let img = finalImage(), let tiff = img.tiffRepresentation,
              let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) else { return }
        let p = NSSavePanel()
        p.allowedContentTypes = [.png]
        p.nameFieldStringValue = (folder?.lastPathComponent ?? theme.name) + " icon.png"
        if p.runModal() == .OK, let u = p.url {
            do { try png.write(to: u); note = Note(text: "Saved \(u.lastPathComponent).") }
            catch { note = Note(text: error.localizedDescription, isError: true) }
        }
    }

    /// Dropped on the preview: a picture goes onto the folder (as the emblem, or the front in the Art style).
    func dropOnPreview(_ providers: [NSItemProvider]) -> Bool {
        guard let p = providers.first(where: { $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) }) else { return false }
        _ = p.loadObject(ofClass: URL.self) { url, _ in
            guard let url else { return }
            Task { @MainActor in
                let isImage = (try? url.resourceValues(forKeys: [.contentTypeKey]))?.contentType?.conforms(to: .image) == true
                guard isImage else { self.setFolder(url); return }
                var t = self.theme
                t.imagePath = url.path
                if t.style != .art { t.peek = .image }
                self.theme = t
            }
        }
        return true
    }

    /// Folders become the target; image files become the picture.
    func drop(_ providers: [NSItemProvider]) -> Bool {
        guard let p = providers.first(where: { $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) }) else { return false }
        _ = p.loadObject(ofClass: URL.self) { url, _ in
            guard let url else { return }
            Task { @MainActor in
                let isImage = (try? url.resourceValues(forKeys: [.contentTypeKey]))?.contentType?.conforms(to: .image) == true
                if isImage { self.useImage(url) } else { self.setFolder(url) }
            }
        }
        return true
    }
}
