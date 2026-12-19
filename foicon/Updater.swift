import AppKit
import CryptoKit
import os
import SwiftUI

/// Keeps Foicon up to date from its GitHub releases. It looks for a newer version, downloads it in the
/// background, checks it, and puts it in place when Foicon quits or when the user presses Restart.
@MainActor
final class Updater: ObservableObject {
    static let shared = Updater()

    enum State: Equatable {
        case idle, checking
        /// a newer version exists, and isn't downloaded (automatic updates are off, or Foicon can't replace itself)
        case available(String)
        case downloading(String)
        /// downloaded, checked and waiting for a restart
        case ready(String)
    }

    struct Failure: LocalizedError {
        let errorDescription: String?
        init(_ s: String) { errorDescription = s }
    }

    @Published private(set) var state: State = .idle
    @Published var automatic = UserDefaults.standard.object(forKey: "updateAutomatically") as? Bool ?? true {
        didSet {
            UserDefaults.standard.set(automatic, forKey: "updateAutomatically")
            if automatic { Task { await check() } }
        }
    }
    private var offer: Offer?
    private var staged: URL?
    private var lastCheck = Date.distantPast
    private var timer: Timer?

    // MARK: Checking

    /// Looks shortly after launch, then every 6 hours while Foicon stays open.
    func start() {
        guard timer == nil else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 1800, repeats: true) { _ in
            Task { @MainActor in
                let u = Updater.shared
                if u.automatic, Date().timeIntervalSince(u.lastCheck) > 6 * 3600 { await u.check() }
            }
        }
        Task {
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            if automatic { await check() }
        }
    }

    /// Returns a message for the user. Automatic checks ignore it: nobody asked, so nothing is said.
    @discardableResult
    func check() async -> (text: String, isError: Bool) {
        switch state {
        case .checking, .downloading: return ("Already looking for an update.", false)
        case .ready(let v): return ("Foicon \(v) is ready. Restart to update.", false)
        case .idle, .available: break
        }
        state = .checking
        lastCheck = Date()
        do {
            guard let found = try await Self.latest(), Self.isNewer(found.version, than: Self.current) else {
                offer = nil; state = .idle
                return ("Foicon \(Self.current) is the latest version.", false)
            }
            offer = found
            state = .available(found.version)
            if automatic && Self.canReplaceItself { return await download() }
            return ("Foicon \(found.version) is available.", false)
        } catch {
            Self.log.error("check failed: \(error.localizedDescription, privacy: .public)")
            state = offer.map { .available($0.version) } ?? .idle
            return (error.localizedDescription, true)
        }
    }

    @discardableResult
    func download() async -> (text: String, isError: Bool) {
        guard case .available = state, let offer else { return ("There's no update to download.", true) }
        state = .downloading(offer.version)
        do {
            staged = try await Self.fetch(offer)
            state = .ready(offer.version)
            return ("Foicon \(offer.version) is ready. Restart to update.", false)
        } catch {
            Self.log.error("download failed: \(error.localizedDescription, privacy: .public)")
            state = .available(offer.version)
            return (error.localizedDescription, true)
        }
    }

    // MARK: Installing

    /// The button in the sidebar: downloads first if needed, then restarts into the new version.
    /// Returns a message only when something went wrong.
    func updateNow() async -> String? {
        if case .available = state {
            guard Self.canReplaceItself else {
                if let page = offer?.page { NSWorkspace.shared.open(page) }
                return "Move Foicon to your Applications folder so it can update itself. The download page is open."
            }
            let r = await download()
            if r.isError { return r.text }
        }
        guard case .ready = state else { return nil }
        do { try swap() } catch { return "The update couldn't be installed. \(error.localizedDescription)" }
        // reopen once this copy has quit
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", "while kill -0 \"$1\" 2>/dev/null; do sleep 0.2; done; open \"$2\"", "sh",
                       String(ProcessInfo.processInfo.processIdentifier), Bundle.main.bundlePath]
        try? p.run()
        NSApp.terminate(nil)
        return nil
    }

    /// On quit: a downloaded update goes in, ready for next time.
    func installOnQuit() {
        Self.log.notice("quitting, update \(self.staged == nil ? "not ready" : "ready", privacy: .public)")
        guard automatic else { return }
        do { try swap() } catch { Self.log.error("update not installed: \(error.localizedDescription, privacy: .public)") }
    }
    private static let log = Logger(subsystem: "io.github.bunduuk.foicon", category: "update")

    /// Puts the new app where this one is. If that fails, the old one goes back.
    func swap() throws {
        guard let new = staged else { return }
        try install(new)
        staged = nil
    }

    func install(_ new: URL) throws {
        let fm = FileManager.default, app = Bundle.main.bundleURL
        let old = new.deletingLastPathComponent().appendingPathComponent("previous.app")
        try fm.moveItem(at: app, to: old)
        do { try fm.moveItem(at: new, to: app) }
        catch { try? fm.moveItem(at: old, to: app); throw error }
        try? fm.removeItem(at: new.deletingLastPathComponent())
    }

    // MARK: GitHub

    struct Offer { let version: String, zip: URL, sha256: String, page: URL }

    private struct Release: Decodable {
        struct Asset: Decodable { let name: String, browser_download_url: URL, digest: String? }
        let tag_name: String, html_url: URL, assets: [Asset]
    }

    static let repo = "bunduuk/foicon"
    nonisolated static var current: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0" }

    /// tools/test.sh points this at a file on disk. Only file addresses are accepted.
    nonisolated static var testFeed: URL? {
        ProcessInfo.processInfo.environment["FOICON_UPDATE_FEED"].flatMap(URL.init(string:)).flatMap { $0.isFileURL ? $0 : nil }
    }

    /// The newest release, or nil when there is none.
    nonisolated static func latest() async throws -> Offer? {
        var q = URLRequest(url: testFeed ?? URL(string: "https://api.github.com/repos/\(repo)/releases/latest")!,
                           cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        q.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        q.setValue("Foicon", forHTTPHeaderField: "User-Agent")
        let data: Data, answer: URLResponse
        do { (data, answer) = try await URLSession.shared.data(for: q) }
        catch { throw Failure("Foicon couldn't reach GitHub to look for an update.") }
        if let code = (answer as? HTTPURLResponse)?.statusCode {
            if code == 404 { return nil }
            guard code == 200 else { throw Failure("GitHub couldn't be checked for an update (error \(code)).") }
        }
        guard let r = try? JSONDecoder().decode(Release.self, from: data) else { throw Failure("GitHub's answer couldn't be read.") }
        let version = r.tag_name.trimmingCharacters(in: CharacterSet(charactersIn: "vV "))
        // only this project's own release file, and only with the fingerprint GitHub gives for it
        guard let a = r.assets.first(where: { $0.name == "Foicon-\(version).zip" }),
              testFeed != nil ? a.browser_download_url.isFileURL
                              : a.browser_download_url.absoluteString.hasPrefix("https://github.com/\(repo)/releases/download/"),
              let digest = a.digest, digest.hasPrefix("sha256:") else { return nil }
        let page = r.html_url.absoluteString.hasPrefix("https://github.com/\(repo)/") ? r.html_url : URL(string: "https://github.com/\(repo)/releases")!
        return Offer(version: version, zip: a.browser_download_url, sha256: String(digest.dropFirst(7)).lowercased(), page: page)
    }

    /// Downloads and unpacks a release next to the app, and makes sure it's the Foicon it claims to be.
    nonisolated static func fetch(_ offer: Offer) async throws -> URL {
        let fm = FileManager.default
        let file: URL, answer: URLResponse
        do { (file, answer) = try await URLSession.shared.download(from: offer.zip) }
        catch { throw Failure("The update didn't finish downloading. Foicon will try again later.") }
        defer { if !offer.zip.isFileURL { try? fm.removeItem(at: file) } }
        if let code = (answer as? HTTPURLResponse)?.statusCode, code != 200 { throw Failure("The update couldn't be downloaded (error \(code)).") }
        let sum = SHA256.hash(data: try Data(contentsOf: file, options: .mappedIfSafe)).map { String(format: "%02x", $0) }.joined()
        guard sum == offer.sha256 else { throw Failure("The update doesn't match GitHub's copy, so it wasn't installed.") }
        // a temporary folder on the same disk as the app, so swapping is a quick rename
        let dir = try fm.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: Bundle.main.bundleURL, create: true)
        do {
            guard run("/usr/bin/ditto", ["-x", "-k", file.path, dir.path]) else { throw Failure("The update couldn't be unpacked.") }
            let app = dir.appendingPathComponent("Foicon.app")
            // read the file itself: Bundle would cache it
            let info = NSDictionary(contentsOf: app.appendingPathComponent("Contents/Info.plist"))
            guard info?["CFBundleIdentifier"] as? String == Bundle.main.bundleIdentifier,
                  info?["CFBundleShortVersionString"] as? String == offer.version,
                  run("/usr/bin/codesign", ["--verify", "--deep", "--strict", app.path])
            else { throw Failure("The update is damaged or isn't Foicon \(offer.version), so it wasn't installed.") }
            return app
        } catch { try? fm.removeItem(at: dir); throw error }
    }

    /// False when macOS runs Foicon from a temporary copy (straight from Downloads) or its folder is read-only.
    nonisolated static var canReplaceItself: Bool {
        let app = Bundle.main.bundleURL, fm = FileManager.default
        return app.pathExtension == "app" && !app.path.contains("/AppTranslocation/")
            && fm.isWritableFile(atPath: app.path) && fm.isWritableFile(atPath: app.deletingLastPathComponent().path)
    }

    nonisolated static func isNewer(_ a: String, than b: String) -> Bool { a.compare(b, options: .numeric) == .orderedDescending }

    private nonisolated static func run(_ tool: String, _ args: [String]) -> Bool {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: tool); p.arguments = args
        p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return false }
        p.waitUntilExit()
        return p.terminationStatus == 0
    }
}

/// In the sidebar when there's a newer version.
struct UpdateCard: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject private var updater = Updater.shared

    var body: some View {
        switch updater.state {
        case .idle, .checking: EmptyView()
        case .downloading(let v): card("Downloading Foicon \(v)…", nil)
        case .available(let v): card("Foicon \(v) is available", "Update now")
        case .ready(let v): card("Foicon \(v) is ready", "Restart to update")
        }
    }

    private func card(_ title: String, _ action: String?) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(title, systemImage: "arrow.down.circle.fill").font(Typo.small).foregroundColor(Look.text)
            if let action {
                Button {
                    Task { if let problem = await updater.updateNow() { model.note = .init(text: problem, isError: true) } }
                } label: {
                    Text(action).font(Typo.bodyStrong).foregroundColor(Look.teal).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Foicon closes and opens again as the new version")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Look.teal.opacity(0.08), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Look.teal.opacity(0.22)))
    }
}

/// The app menu's update items.
struct UpdateMenu: View {
    @ObservedObject var model: AppModel
    @ObservedObject private var updater = Updater.shared

    var body: some View {
        Button("Check for Updates…") {
            Task { let r = await updater.check(); model.note = .init(text: r.text, isError: r.isError) }
        }
        Toggle("Update Automatically", isOn: $updater.automatic)
    }
}
