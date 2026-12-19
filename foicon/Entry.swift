import AppKit
import SwiftUI

/// `Foicon --cli …` runs a command and exits before any window opens (used by tools/test.sh).
/// Otherwise the SwiftUI app starts.
@main
enum Entry {
    @MainActor static func main() {
        let args = CommandLine.arguments
        if args.count > 1 && args[1] == "--cli" { exit(CLI.run(Array(args.dropFirst(2)))) }
        FoiconApp.main()
    }
}

enum CLI {
    static let usage = """
    usage: Foicon --cli <command>
      presets                          list the built-in themes
      appicon <out.png> [size] [--no-tile]  draw Foicon's own app icon
      render <theme|image> <out.png> [size] [logo|cover|art|asIs] [look] [style]  draw a theme, or an icon made from an image
      apply <theme|image> <folder>     set a folder's icon (backs up the old one)
      clear <folder>                   back to the default icon (backs up the old one)
      status <folder>                  show whether the folder has a custom icon
      backups <folder>                 list the folder's backups, newest first
      restore <folder> [n]             put backup n back (default 0, the newest)
      update [--check]                 install the newest version of Foicon, or only look for one
    """

    @MainActor static func run(_ a: [String]) -> Int32 {
        func fail(_ s: String) -> Int32 { FileHandle.standardError.write((s + "\n").data(using: .utf8)!); return 1 }
        func folderArg(_ s: String) -> URL { URL(fileURLWithPath: (s as NSString).expandingTildeInPath) }
        guard let cmd = a.first else { return fail(usage) }
        do {
            switch (cmd, a.count) {
            case ("appicon", 2...4):
                let rest = a.dropFirst(2)
                let size = rest.compactMap { Int($0) }.first ?? 1024
                guard let cg = FolderArt.appIcon(size: size, tile: !rest.contains("--no-tile")),
                      let png = NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:]) else { return fail("could not draw the app icon") }
                try png.write(to: folderArg(a[1]))
                print("written \(a[1])")
            case ("snapshot", 2...):
                // Draws the window offscreen for layout checks and reports whether the page fits (no scrolling).
                // snapshot <out.png> [create|image|backups] [customise] [style] [badge|symbol|emoji|text|image|none] [decoration] [picture=<file> [art-photo]] [folder [apply-now]]
                let model = AppModel()
                var wantArt = false, wantApply = false
                for arg in a.dropFirst(2) {
                    if let p = AppModel.Page(rawValue: arg) { model.page = p }
                    else if let p = Peek(rawValue: arg) { model.theme.peek = p }
                    else if let st = FolderStyle(rawValue: arg) { model.theme.style = st }
                    else if let d = Decoration(rawValue: arg), d != .none { model.theme.decoration = d }
                    else if arg == "update-now" { Task { await Updater.shared.check() } }
                    else if arg == "apply-now" { wantApply = true }
                    else if arg == "art-photo" { wantArt = true }
                    else if arg == "customise" { model.setCustomising(true) }
                    else if arg.hasPrefix("picture=") { model.imageURL = folderArg(String(arg.dropFirst(8))) }
                    else { model.setFolder(folderArg(arg)) }
                }
                if wantArt { RunLoop.main.run(until: Date().addingTimeInterval(1.5)); model.pictureUse = .art }
                if model.customising && model.imageURL != nil {   // "Change colours or style" from the picture
                    RunLoop.main.run(until: Date().addingTimeInterval(1.5)); model.designFromPicture()
                }
                if wantApply { model.apply() }
                RunLoop.main.run(until: Date().addingTimeInterval(4))   // let the previews and thumbnails draw
                let page = NSHostingView(rootView: PageContent().frame(width: Look.page.width).environmentObject(model))
                let h = page.fittingSize.height
                print("page height: \(Int(h)) of \(Int(Look.page.height))" + (h > Look.page.height ? "  (scrolls)" : ""))
                let view = NSHostingView(rootView: ContentView().environmentObject(model))
                view.frame = NSRect(origin: .zero, size: Look.window)
                view.layoutSubtreeIfNeeded()
                guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return fail("could not draw the window") }
                view.cacheDisplay(in: view.bounds, to: rep)
                try rep.representation(using: .png, properties: [:])?.write(to: folderArg(a[1]))
                print("written \(a[1])")
            case ("update", _):
                let check = a.contains("--check")
                var result: Int32?
                Task { @MainActor in
                    do {
                        guard let o = try await Updater.latest(), Updater.isNewer(o.version, than: Updater.current) else {
                            print("Foicon \(Updater.current) is the latest version."); result = 0; return
                        }
                        if check { print("Foicon \(o.version) is available."); result = 0; return }
                        guard Updater.canReplaceItself else { throw Updater.Failure("Move Foicon to your Applications folder so it can update itself.") }
                        try Updater.shared.install(try await Updater.fetch(o))
                        print("Updated to Foicon \(o.version)."); result = 0
                    } catch { result = fail(error.localizedDescription) }
                }
                while result == nil { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
                return result!
            case ("presets", _):
                Presets.all.forEach { print($0.id) }
            case ("render", 3...):
                let size = a.count > 3 ? Int(a[3]) ?? 1024 : 1024
                if Presets.named(a[1]) == nil {
                    guard let pic = Picture.at(a[1]) else { return fail("not a theme or a readable image: \(a[1])") }
                    let use = a.count > 4 ? PictureUse(rawValue: a[4]) ?? pic.best : pic.best
                    print("picture: \(pic.best.rawValue)")
                    var made = Picture.theme(a[1], use: use, art: a.count > 5 ? ArtLook(rawValue: a[5]) ?? .night : .night)
                    if let st = a.dropFirst(5).compactMap({ FolderStyle(rawValue: $0) }).first { made.style = st }
                    let img = use == .asIs ? Picture.squared(NSImage(cgImage: pic.image, size: .zero)) : FolderArt.image(made, size: size)
                    guard let tiff = img?.tiffRepresentation, let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) else { return fail("could not draw \(a[1])") }
                    try png.write(to: folderArg(a[2]))
                    print("written \(a[2])")
                    return 0
                }
                let t = Presets.named(a[1])!
                guard let png = FolderArt.png(t, size: size) else { return fail("could not draw \(a[1])") }
                try png.write(to: folderArg(a[2]))
                print("written \(a[2])")
            case ("apply", 3):
                let folder = folderArg(a[2])
                let img: NSImage
                if let t = Presets.named(a[1]) {
                    guard let i = FolderArt.image(t) else { return fail("could not draw \(a[1])") }
                    img = i
                } else {
                    guard let pic = Picture.at(a[1]), let whole = NSImage(contentsOfFile: (a[1] as NSString).expandingTildeInPath) else { return fail("not a theme or a readable image: \(a[1])") }
                    guard let i = pic.best == .asIs ? whole : FolderArt.image(Picture.theme(a[1], use: pic.best)) else { return fail("could not draw \(a[1])") }
                    img = i
                }
                let b = try FolderIcons.apply(img, to: folder)
                print("icon set: \(folder.path)" + (b != nil ? " (old icon backed up)" : ""))
            case ("clear", 2):
                let folder = folderArg(a[1])
                let b = try FolderIcons.clear(folder)
                print("icon cleared: \(folder.path)" + (b != nil ? " (old icon backed up)" : ""))
            case ("status", 2):
                let st = FolderIcons.state(of: folderArg(a[1]))
                print("custom icon: \(st.isCustom ? "yes" : "no")")
                print("fork bytes: \(st.fork?.count ?? 0)")
                print("attrs: \(st.attrs.keys.sorted().joined(separator: ", "))")
                print("hash: \(st.hasAnything ? st.hash : "-")")
            case ("backups", 2):
                for (i, b) in Backups.list(for: folderArg(a[1])).enumerated() {
                    print("\(i)  \(b.date)  \(b.hash.prefix(12))  \(b.id)")
                }
            case ("restore", 2...3):
                let folder = folderArg(a[1])
                let list = Backups.list(for: folder)
                let n = a.count > 2 ? Int(a[2]) ?? 0 : 0
                guard list.indices.contains(n) else { return fail("no backup \(n) for \(folder.path)") }
                try FolderIcons.restore(list[n], to: folder)
                print("restored backup \(n): \(folder.path)")
            default:
                return fail(usage)
            }
        } catch {
            return fail(error.localizedDescription)
        }
        return 0
    }
}
