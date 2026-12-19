import SwiftUI
import AppKit

// MARK: - Look

/// Midnight + aurora: an inky midnight background,
/// teal fading into lime for actions, soft violet as the second colour.
enum Look {
    static let teal = RGB(46, 230, 197).color, lime = RGB(166, 240, 74).color, violet = RGB(139, 124, 255).color
    /// Warnings and errors only.
    static let coral = RGB(255, 122, 100).color
    static let bgTop = RGB(11, 16, 32).color, bgBottom = RGB(5, 7, 15).color
    static let accent = LinearGradient(colors: [teal, lime], startPoint: .topLeading, endPoint: .bottomTrailing)
    static let aurora = LinearGradient(colors: [violet, teal, lime], startPoint: .leading, endPoint: .trailing)
    /// Text on the accent gradient: it is light, so text on it is dark.
    static let onAccent = RGB(6, 24, 28).color
    static let text = Color.white.opacity(0.94), text2 = Color.white.opacity(0.60), text3 = Color.white.opacity(0.40)
    static let hairline = Color.white.opacity(0.08)

    /// Fixed window size. Pages scroll when they're long, but never show a scrollbar.
    static let window = CGSize(width: 1000, height: 660)
    static let sidebarWidth: CGFloat = 228
    /// The space a page has: what `--cli snapshot` checks pages against.
    static let page = CGSize(width: window.width - sidebarWidth - 24 - 24 - 36, height: window.height - 48 - 28)
}

/// Type: bold display titles, the system font for everything you read or tap, small spaced capitals for labels.
enum Typo {
    static let display = Font.system(size: 28, weight: .bold)
    static let brand = Font.system(size: 19, weight: .bold)
    static let title = Font.system(size: 15, weight: .semibold)
    static let body = Font.system(size: 13.5)
    static let bodyStrong = Font.system(size: 13.5, weight: .medium)
    static let small = Font.system(size: 12)
    static let label = Font.system(size: 10.5, weight: .semibold)
}

extension View {
    /// Liquid Glass on macOS 26, frosted material before that.
    @ViewBuilder
    func glass<S: Shape>(_ shape: S) -> some View {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            self.glassEffect(.regular, in: shape)
        } else {
            self.background(.ultraThinMaterial, in: shape).overlay(shape.stroke(Look.hairline))
        }
        #else
        self.background(.ultraThinMaterial, in: shape).overlay(shape.stroke(Look.hairline))
        #endif
    }

    func card(padding: CGFloat = 20) -> some View {
        self.padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .glass(RoundedRectangle(cornerRadius: 22, style: .continuous))
    }
}

/// A quiet notice strip: a faint tint, a hairline border in the same colour, an icon and one plain sentence.
/// The same idea as Nivra's settings notes, in Foicon's teal.
struct Notice: View {
    let text: String
    var icon = "info.circle"
    var tint = Look.teal

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: icon).font(.system(size: 13.5, weight: .semibold)).foregroundColor(tint)
            Text(text).font(Typo.small).foregroundColor(Look.text.opacity(0.85))
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
        .background(tint.opacity(0.08), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(tint.opacity(0.22)))
    }
}

struct SectionLabel: View {
    let text: String
    var body: some View {
        Text(text.uppercased()).font(Typo.label).tracking(1.2).foregroundColor(Look.text3)
    }
}

/// Whether Foicon is on screen and in front. The backdrop stops moving when it isn't, so a window left
/// behind other apps costs nothing. (The same idea as Nivra's AppActivity.)
@MainActor
final class AppActivity: ObservableObject {
    static let shared = AppActivity()
    @Published private(set) var visible = true

    private init() {
        let names: [Notification.Name] = [
            NSApplication.didBecomeActiveNotification, NSApplication.didResignActiveNotification,
            NSWindow.didChangeOcclusionStateNotification, NSWindow.willCloseNotification,
            NSWindow.didMiniaturizeNotification, NSWindow.didDeminiaturizeNotification,
        ]
        for name in names {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in
                    self?.refresh()
                    try? await Task.sleep(nanoseconds: 300_000_000)   // closing windows are still "visible" for a moment
                    self?.refresh()
                }
            }
        }
        refresh()
    }

    private func refresh() {
        guard let app = NSApp else { return }
        let seen = app.isActive && app.windows.contains { $0.isVisible && !$0.isMiniaturized && $0.occlusionState.contains(.visible) }
        if seen != visible { visible = seen }
    }
}

/// Midnight with soft teal, violet and lime glows that slowly drift behind the glass, like Nivra's
/// background. 12 frames a second, and frozen whenever Foicon isn't the app in front.
struct Backdrop: View {
    @ObservedObject private var activity = AppActivity.shared

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 12.0, paused: !activity.visible)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            GeometryReader { geo in
                ZStack {
                    LinearGradient(colors: [Look.bgTop, Look.bgBottom], startPoint: .top, endPoint: .bottom)
                    blob(Look.teal, 540, 0.24, geo, x: 0.24 + 0.13 * sin(t / 9), y: 0.22 + 0.12 * cos(t / 11))
                    blob(Look.violet, 520, 0.28, geo, x: 0.84 + 0.10 * cos(t / 8), y: 0.80 + 0.12 * sin(t / 10))
                    blob(Look.lime, 380, 0.10, geo, x: 0.60 + 0.15 * sin(t / 12), y: 0.40 + 0.14 * cos(t / 7))
                }
                .drawingGroup()
            }
        }
        .ignoresSafeArea()
    }

    private func blob(_ c: Color, _ size: CGFloat, _ opacity: Double, _ geo: GeometryProxy, x: Double, y: Double) -> some View {
        Circle().fill(c.opacity(opacity)).frame(width: size, height: size).blur(radius: 120)
            .position(x: geo.size.width * x, y: geo.size.height * y)
    }
}

// MARK: - Buttons

/// The main action: the teal-to-lime gradient in a capsule, dark text. Flat, no shadow.
struct PrimaryButtonStyle: ButtonStyle {
    var full = false
    var compact = false
    func makeBody(configuration: Configuration) -> some View { Inner(configuration: configuration, full: full, compact: compact) }
    struct Inner: View {
        let configuration: Configuration
        let full: Bool, compact: Bool
        @Environment(\.isEnabled) var enabled
        @State private var hover = false
        var body: some View {
            configuration.label
                .font(.system(size: compact ? 12.5 : 14, weight: .semibold))
                .lineLimit(1)
                .foregroundColor(enabled ? Look.onAccent : Color.white.opacity(0.35))
                .padding(.horizontal, compact ? 13 : 20).padding(.vertical, compact ? 6 : 10)
                .frame(maxWidth: full ? .infinity : nil)
                .background(enabled ? AnyShapeStyle(Look.accent) : AnyShapeStyle(Color.white.opacity(0.08)), in: Capsule())
                .overlay(Capsule().fill(Color.white.opacity(hover && enabled ? 0.18 : 0)))
                .contentShape(Capsule())
                .scaleEffect(configuration.isPressed ? 0.96 : 1)
                .animation(.spring(response: 0.28, dampingFraction: 0.7), value: configuration.isPressed)
                .animation(.easeOut(duration: 0.18), value: hover)
                .onHover { hover = $0 }
        }
    }
}

/// A quiet glass capsule for everything else.
struct GhostButtonStyle: ButtonStyle {
    var full = false
    func makeBody(configuration: Configuration) -> some View { Inner(configuration: configuration, full: full) }
    struct Inner: View {
        let configuration: Configuration
        let full: Bool
        @Environment(\.isEnabled) var enabled
        @State private var hover = false
        var body: some View {
            configuration.label
                .font(.system(size: 13, weight: .medium))
                .lineLimit(1)
                .foregroundColor(Look.text)
                .padding(.horizontal, 15).padding(.vertical, 8)
                .frame(maxWidth: full ? .infinity : nil)
                .glass(Capsule())
                .overlay(Capsule().fill(Color.white.opacity(hover && enabled ? 0.08 : 0)))
                .contentShape(Capsule())
                .opacity(enabled ? 1 : 0.4)
                .scaleEffect(configuration.isPressed ? 0.96 : 1)
                .animation(.spring(response: 0.28, dampingFraction: 0.7), value: configuration.isPressed)
                .animation(.easeOut(duration: 0.18), value: hover)
                .onHover { hover = $0 }
        }
    }
}

/// A round glass button with one symbol.
struct IconButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { Inner(configuration: configuration) }
    struct Inner: View {
        let configuration: Configuration
        @Environment(\.isEnabled) var enabled
        @State private var hover = false
        var body: some View {
            configuration.label
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(Look.text)
                .frame(width: 34, height: 34)
                .glass(Circle())
                .overlay(Circle().fill(Color.white.opacity(hover && enabled ? 0.1 : 0)))
                .contentShape(Circle())
                .opacity(enabled ? 1 : 0.4)
                .scaleEffect(configuration.isPressed ? 0.92 : 1)
                .animation(.spring(response: 0.28, dampingFraction: 0.7), value: configuration.isPressed)
                .onHover { hover = $0 }
        }
    }
}

/// A row of choices in a faint pill; the chosen one is lit, in teal.
struct ChipPicker<T: Hashable>: View {
    @Binding var selection: T
    let options: [(T, String)]
    var body: some View {
        HStack(spacing: 2) {
            ForEach(options.indices, id: \.self) { i in
                let (value, label) = options[i]
                let on = value == selection
                Button { selection = value } label: {
                    Text(label)
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundColor(on ? Look.teal : Look.text2)
                        .padding(.horizontal, 12).padding(.vertical, 6)
                        .background(on ? Color.white.opacity(0.11) : Color.clear, in: Capsule())
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(Color.white.opacity(0.05), in: Capsule())
        .animation(.easeOut(duration: 0.18), value: selection)
    }
}

/// A colour well.
struct Swatch: View {
    @Binding var color: Color
    var body: some View {
        ColorPicker("", selection: $color, supportsOpacity: false).labelsHidden()
    }
}

// MARK: - Window

struct ContentView: View {
    @EnvironmentObject var model: AppModel
    @State private var dropping = false
    private var designing: Bool { model.page == .create && model.customising }

    var body: some View {
        ZStack {
            Backdrop()
            HStack(spacing: 0) {
                Sidebar()
                    .frame(width: Look.sidebarWidth)
                    .padding(12)
                // pages scroll when they need to, with no scrollbar; the edges fade so content slides out softly
                ScrollView(.vertical, showsIndicators: false) {
                    PageContent()
                        .padding(.leading, 24).padding(.trailing, 36)
                        .padding(.top, 48).padding(.bottom, designing ? 0 : 36)
                        .frame(maxWidth: .infinity, alignment: .topLeading)
                }
                .scrollDisabled(designing)          // the editor scrolls its choices itself, so the preview stays put
                .id("\(model.page)\(designing)")    // every page opens at its top
                .mask(VStack(spacing: 0) {
                    LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: 30)
                    Color.black
                    LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: 30)
                })
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
            if let note = model.note {
                VStack {
                    Spacer()
                    Label(note.text, systemImage: note.isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                        .font(Typo.bodyStrong)
                        .foregroundColor(note.isError ? Look.coral : Look.text)
                        .lineLimit(2)
                        .padding(.horizontal, 18).padding(.vertical, 10)
                        .glass(Capsule())
                        .padding(.bottom, 26)
                        .padding(.leading, Look.sidebarWidth + 24)
                        .onTapGesture { model.note = nil }
                }
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .zIndex(5)
            }
            if dropping {
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .strokeBorder(Look.aurora, style: StrokeStyle(lineWidth: 2.5, dash: [10, 6]))
                    .padding(8)
                    .allowsHitTesting(false)
            }
        }
        .animation(.spring(response: 0.4, dampingFraction: 0.85), value: model.note)
        .font(Typo.body)
        .foregroundColor(Look.text)
        .frame(width: Look.window.width, height: Look.window.height)
        .preferredColorScheme(.dark)
        .tint(Look.teal)
        .onDrop(of: [.fileURL], isTargeted: $dropping) { model.drop($0) }
    }
}

/// The page that the sidebar has chosen.
struct PageContent: View {
    @EnvironmentObject var model: AppModel
    var body: some View {
        Group {
            switch model.page {
            case .create: CreatePage()
            case .image: ImagePage()
            case .backups: BackupsPage()
            }
        }
        .id(model.page)
        .transition(.opacity.combined(with: .offset(y: 8)))
        .animation(.spring(response: 0.4, dampingFraction: 0.86), value: model.page)
    }
}

struct PageHeader<Trailing: View>: View {
    let title: String
    let subtitle: String
    @ViewBuilder var trailing: Trailing
    var body: some View {
        HStack(alignment: .bottom) {
            VStack(alignment: .leading, spacing: 5) {
                Text(title).font(Typo.display)
                Text(subtitle).font(Typo.body).foregroundColor(Look.text2).lineLimit(1)
            }
            Spacer()
            trailing
        }
    }
}

// MARK: - Sidebar

struct Sidebar: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Image(nsImage: NSWorkspace.shared.icon(forFile: Bundle.main.bundlePath))
                    .resizable().frame(width: 34, height: 34)
                Text("Foicon").font(Typo.brand)
                Spacer(minLength: 0)
                Button { model.startNew() } label: { Image(systemName: "plus") }
                    .buttonStyle(IconButtonStyle())
                    .disabled(!model.canStartNew)
                    .help("New icon: clear everything and start again (⌘N)")
            }
            .padding(.top, 26).padding(.horizontal, 6)

            FolderTarget().padding(.top, 22)

            VStack(spacing: 4) {
                ForEach(AppModel.Page.allCases) { p in NavRow(page: p) }
            }
            .padding(.top, 20)

            Spacer(minLength: 12)

            UpdateCard().padding(.bottom, 14)

            VStack(spacing: 8) {
                if model.applied {
                    Button { model.startNew() } label: { Label("Create another icon", systemImage: "plus") }
                        .buttonStyle(PrimaryButtonStyle(full: true))
                        .help("This icon is on the folder. Start a new one.")
                } else {
                    Button { model.apply() } label: { Label("Apply to folder", systemImage: "checkmark") }
                        .buttonStyle(PrimaryButtonStyle(full: true))
                        .keyboardShortcut(.return, modifiers: .command)
                        .disabled(!model.canApply)
                        .help("Set this icon on the folder. The current one is backed up first.")
                }
                Button { model.clear() } label: {
                    Text("Back to default icon").font(Typo.small).foregroundColor(Look.text2)
                        .frame(maxWidth: .infinity).padding(.vertical, 6).contentShape(Rectangle())
                }
                    .buttonStyle(.plain)
                    .disabled(model.folder == nil || !model.hasCustomIcon)
                    .help("Go back to the standard folder icon. The current one is backed up first.")
            }
        }
        .padding(14)
        .frame(maxHeight: .infinity, alignment: .top)
        .glass(RoundedRectangle(cornerRadius: 24, style: .continuous))
    }
}

/// The folder being changed: a drop zone when there's none yet.
struct FolderTarget: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        Button { model.chooseFolder() } label: {
            Group {
                if let f = model.folder {
                    HStack(spacing: 10) {
                        Image(nsImage: model.folderIcon ?? NSWorkspace.shared.icon(forFile: f.path))
                            .resizable().interpolation(.high).frame(width: 46, height: 46)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(f.lastPathComponent).font(Typo.bodyStrong).lineLimit(1)
                            Text((f.deletingLastPathComponent().path as NSString).abbreviatingWithTildeInPath)
                                .font(Typo.small).foregroundColor(Look.text3).lineLimit(1).truncationMode(.middle)
                            Text(model.hasCustomIcon ? "Custom icon" : "Standard icon")
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundColor(model.hasCustomIcon ? Look.teal : Look.text3)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(10)
                    .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                } else {
                    VStack(spacing: 6) {
                        Image(systemName: "folder.badge.plus").font(.system(size: 24)).foregroundStyle(Look.accent)
                        Text("Drop a folder").font(Typo.bodyStrong)
                        Text("or click to choose one").font(Typo.small).foregroundColor(Look.text3)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 16)
                    .background(RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.18), style: StrokeStyle(lineWidth: 1.2, dash: [6, 5])))
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: 16))
        }
        .buttonStyle(.plain)
        .help("Choose the folder to change (you can also drop one anywhere on the window)")
    }
}

struct NavRow: View {
    @EnvironmentObject var model: AppModel
    let page: AppModel.Page
    @State private var hover = false

    var body: some View {
        let on = model.page == page
        Button { model.page = page } label: {
            HStack(spacing: 11) {
                Image(systemName: page.symbol).font(.system(size: 14)).frame(width: 20)
                Text(page.title).font(Typo.bodyStrong)
                Spacer()
                if page == .backups && !model.backups.isEmpty {
                    Text("\(model.backups.count)").font(.system(size: 11, weight: .semibold)).foregroundColor(Look.text2)
                        .padding(.horizontal, 7).padding(.vertical, 2)
                        .background(Color.white.opacity(0.1), in: Capsule())
                }
            }
            .foregroundColor(on ? Look.teal : Look.text2)
            .padding(.horizontal, 12).padding(.vertical, 9)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.white.opacity(on ? 0.08 : (hover ? 0.04 : 0))))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
    }
}

// MARK: - Create

/// Gallery first: ready-made icons. Customise swaps in an editor for style, colours and emblem.
struct CreatePage: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            PageHeader(title: model.customising ? "Design your icon" : "Create", subtitle: subtitle) {
                HStack(spacing: 10) {
                    Button { model.setCustomising(!model.customising) } label: {
                        Label(model.customising ? "Back to gallery" : "Design your own",
                              systemImage: model.customising ? "square.grid.2x2" : "paintpalette")
                    }
                    .buttonStyle(GhostButtonStyle())
                    Button { model.exportPNG() } label: { Image(systemName: "square.and.arrow.down") }
                        .buttonStyle(IconButtonStyle())
                        .help("Save the icon as a PNG")
                }
            }
            ZStack(alignment: .topLeading) {
                if model.customising {
                    CustomiseView().transition(.opacity.combined(with: .move(edge: .trailing)))
                } else {
                    GalleryView().transition(.opacity.combined(with: .move(edge: .leading)))
                }
            }
        }
        .animation(.spring(response: 0.42, dampingFraction: 0.88), value: model.customising)
    }

    var subtitle: String {
        let name = model.folder?.lastPathComponent
        if model.customising {
            return "Change the folder icon's style, colours and emblem" + (name.map { " for \($0)" } ?? "")
        }
        return name.map { "Ready-made folder icons for \($0). Pick one, or design your own." }
            ?? "Ready-made folder icons. Pick one, or design your own."
    }
}

struct GalleryView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 26) {
            ForEach(Presets.groups, id: \.title) { group in
                VStack(alignment: .leading, spacing: 12) {
                    SectionLabel(text: group.title)
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 6), spacing: 14) {
                        ForEach(group.ids.compactMap { Presets.named($0) }) { GalleryTile(preset: $0) }
                        if group.ids.contains("art") { DesignTile() }
                    }
                }
            }
            Notice(text: "Before Foicon changes a folder, it keeps the icon the folder had. You can always go back from Backups.",
                   icon: "clock.arrow.circlepath")
        }
    }
}

struct GalleryTile: View {
    @EnvironmentObject var model: AppModel
    let preset: FolderTheme
    @State private var hover = false

    var body: some View {
        let on = model.theme.id == preset.id
        Button { model.usePreset(preset) } label: {
            VStack(spacing: 6) {
                Group {
                    if let img = model.thumbs[preset.id] { Image(nsImage: img).resizable().interpolation(.high) }
                    else { RoundedRectangle(cornerRadius: 14).fill(Color.white.opacity(0.04)) }
                }
                .frame(width: 88, height: 88)
                .scaleEffect(hover ? 1.04 : 1)
                Text(preset.name).font(.system(size: 12, weight: on ? .semibold : .regular))
                    .foregroundColor(on ? Look.teal : Look.text2).lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 7)
            .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color.white.opacity(on ? 0.08 : (hover ? 0.04 : 0))))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Look.teal.opacity(on ? 0.6 : 0), lineWidth: 1.5))
            .contentShape(RoundedRectangle(cornerRadius: 18))
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .animation(.easeOut(duration: 0.15), value: hover)
        .help(preset.style == .art ? "Your own picture on a folder" : "\(preset.name): \(preset.style.label.lowercased()) style")
    }
}

/// The last gallery tile: opens the editor, starting from the icon picked now.
struct DesignTile: View {
    @EnvironmentObject var model: AppModel
    @State private var hover = false

    var body: some View {
        Button { model.setCustomising(true) } label: {
            VStack(spacing: 6) {
                ZStack {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(Look.teal.opacity(hover ? 0.8 : 0.45), style: StrokeStyle(lineWidth: 1.5, dash: [6, 5]))
                    Image(systemName: "paintpalette").font(.system(size: 26, weight: .medium)).foregroundStyle(Look.accent)
                }
                .frame(width: 80, height: 70)
                .padding(.vertical, 9)
                Text("Design your own").font(.system(size: 12, weight: .semibold)).foregroundColor(Look.teal).lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 7)
            .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color.white.opacity(hover ? 0.05 : 0)))
            .contentShape(RoundedRectangle(cornerRadius: 18))
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .help("Make your own folder icon, starting from the one picked now")
    }
}

/// The editor: the preview on the left; style, colours and emblem on the right, all picked by sight.
struct CustomiseView: View {
    /// What's left of the window under the page header.
    static let height = Look.window.height - 48 - 82
    @EnvironmentObject var model: AppModel
    @State private var dropTarget = false

    var body: some View {
        HStack(alignment: .top, spacing: 28) {
            VStack(spacing: 16) {
                Group {
                    if let image = model.preview {
                        Image(nsImage: image).resizable().interpolation(.high).aspectRatio(contentMode: .fit)
                    } else {
                        ProgressView().controlSize(.small)
                    }
                }
                .frame(width: 236, height: 236)
                .overlay(
                    RoundedRectangle(cornerRadius: 24, style: .continuous)
                        .strokeBorder(Look.teal.opacity(dropTarget ? 0.85 : 0), style: StrokeStyle(lineWidth: 2, dash: [8, 5]))
                        .padding(-6)
                )
                .onDrop(of: [.fileURL], isTargeted: $dropTarget) { model.dropOnPreview($0) }
                .help("Drop a picture here to put it on the folder")
                Text(dropTarget ? "Drop to put it on the folder" : "Your folder icon · drop a picture on it")
                    .font(Typo.small).foregroundColor(dropTarget ? Look.teal : Look.text3)
                HStack(spacing: 14) {
                    if model.theme.style == .torn || [.confetti, .snow].contains(model.theme.decoration) {
                        Button { model.theme.seed &+= 1 } label: {
                            Label(model.theme.style == .torn ? "New tear" : "Shuffle", systemImage: "shuffle").font(Typo.small).foregroundColor(Look.text2)
                        }
                        .buttonStyle(.plain)
                        .help(model.theme.style == .torn ? "Rip the paper a different way" : "Scatter the \(model.theme.decoration.label.lowercased()) a different way")
                    }
                }
                .frame(height: 20)
                Notice(text: "Changes show here first. The folder only changes when you press Apply to folder.")
                    .padding(.top, 6)
            }
            .frame(width: 236)

            ScrollView(.vertical, showsIndicators: false) { VStack(alignment: .leading, spacing: 30) {
                block("Folder style", "how the folder is made") { StylePicker() }
                block("Colours", "the front and back of the folder") { PalettePicker() }
                if model.theme.style == .art {
                    block("Picture", "covers the front of the folder") { PicturePicker(hint: nil) }
                } else {
                    block("Emblem", "the picture on the folder") { EmblemPicker() }
                }
                block("Decoration", "small details on the front") { DecorationPicker() }
            }
            .padding(.top, 6).padding(.bottom, 44) }
            .mask(VStack(spacing: 0) {
                LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: 6)
                Color.black
            })
        }
        .frame(height: Self.height, alignment: .top)
    }

    func block<C: View>(_ title: String, _ hint: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                SectionLabel(text: title)
                Text(hint).font(.system(size: 11.5)).foregroundColor(Look.text3.opacity(0.8))
            }
            content()
        }
    }
}

/// Every style, drawn with the current colours and emblem.
struct StylePicker: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 5), spacing: 8) {
            ForEach(FolderStyle.allCases) { style in
                let on = model.theme.style == style
                Button { model.theme.style = style } label: {
                    VStack(spacing: 4) {
                        Group {
                            if let img = model.styleThumbs[style] { Image(nsImage: img).resizable().interpolation(.high) }
                            else { RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(0.04)) }
                        }
                        .frame(width: 54, height: 54)
                        Text(style.label).font(.system(size: 11, weight: on ? .semibold : .regular))
                            .foregroundColor(on ? Look.teal : Look.text3).lineLimit(1).fixedSize()
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.white.opacity(on ? 0.09 : 0)))
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Look.teal.opacity(on ? 0.55 : 0), lineWidth: 1.2))
                    .contentShape(RoundedRectangle(cornerRadius: 14))
                }
                .buttonStyle(.plain)
            }
        }
    }
}

/// Ready colour schemes as round gradient chips, plus your own colours.
struct PalettePicker: View {
    @EnvironmentObject var model: AppModel
    @State private var custom = false

    var body: some View {
        HStack(spacing: 8) {
            ForEach(Palettes.all) { p in
                let on = model.isPalette(p)
                Button { model.usePalette(p) } label: {
                    Circle()
                        .fill(LinearGradient(colors: p.front.map(\.color), startPoint: .bottomLeading, endPoint: .topTrailing))
                        .frame(width: 26, height: 26)
                        .padding(3)
                        .overlay(Circle().strokeBorder(on ? Look.teal : Color.clear, lineWidth: 2))
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .help(p.name)
            }
            let own = !Palettes.all.contains { model.isPalette($0) }
            Button { custom.toggle() } label: {
                Image(systemName: "eyedropper").font(.system(size: 12, weight: .semibold)).foregroundColor(Look.text2)
                    .frame(width: 26, height: 26)
                    .background(Circle().fill(Color.white.opacity(0.07)))
                    .padding(3)
                    .overlay(Circle().strokeBorder(own ? Look.teal : Color.clear, lineWidth: 2))
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .help("Your own colours")
            .popover(isPresented: $custom, arrowEdge: .bottom) { CustomColours().environmentObject(model) }
        }
    }
}

struct CustomColours: View {
    @EnvironmentObject var model: AppModel
    func stop(_ i: Int) -> Binding<Color> {
        Binding(get: { model.theme.front[i].color }, set: { model.theme.front[i] = RGB($0) })
    }
    var back: Binding<Color> { Binding(get: { model.theme.back.color }, set: { model.theme.back = RGB($0) }) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Your own colours").font(Typo.title)
            HStack(spacing: 8) {
                Text("Front").font(Typo.small).foregroundColor(.secondary).frame(width: 40, alignment: .leading)
                Swatch(color: stop(0)); Swatch(color: stop(1)); Swatch(color: stop(2))
            }
            HStack(spacing: 8) {
                Text("Back").font(Typo.small).foregroundColor(.secondary).frame(width: 40, alignment: .leading)
                Swatch(color: back)
            }
        }
        .padding(16)
    }
}

/// What goes on the folder, chosen by sight: symbols and emoji as tiles, never by name.
struct EmblemPicker: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ChipPicker(selection: $model.theme.peek, options: Peek.allCases.map { ($0, $0.label) })
            switch model.theme.peek {
            case .symbol:
                grid(symbolChoices.map { $0.0 }) { name in
                    Image(systemName: name).font(.system(size: 13))
                } isOn: { model.theme.symbol == $0 } pick: { model.theme.symbol = $0 }
                    help: { name in symbolChoices.first { $0.0 == name }?.1 ?? "" }
                InkPicker()
            case .emoji:
                grid(emojiChoices) { Text($0).font(.system(size: 15)) } isOn: { model.theme.emoji == $0 } pick: { model.theme.emoji = $0 } help: { _ in "" }
                HStack(spacing: 10) {
                    field("Or type your own", $model.theme.emoji)
                    InkPicker()
                }
            case .text:
                HStack(spacing: 10) {
                    field("A word or a year", $model.theme.text)
                        .onChange(of: model.theme.text) { v in if v.count > 12 { model.theme.text = String(v.prefix(12)) } }
                    InkPicker()
                }
                Text("Short works best: a word, a year or initials.").font(Typo.small).foregroundColor(Look.text3)
            case .image:
                PicturePicker(hint: nil)
            case .badge:
                Text("Doddy's pixel download badge.").font(Typo.small).foregroundColor(Look.text3)
            case .none:
                Text("Just the folder and its colours.").font(Typo.small).foregroundColor(Look.text3)
            }
        }
    }

    func field(_ prompt: String, _ text: Binding<String>) -> some View {
        TextField(prompt, text: text)
            .textFieldStyle(.plain).font(.system(size: 13))
            .padding(.horizontal, 10).padding(.vertical, 6)
            .frame(width: 170)
            .background(Color.black.opacity(0.25), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).stroke(Look.hairline))
    }

    func grid<T: Hashable, V: View>(_ items: [T], @ViewBuilder cell: @escaping (T) -> V, isOn: @escaping (T) -> Bool,
                                     pick: @escaping (T) -> Void, help: @escaping (T) -> String) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 12), spacing: 4) {
            ForEach(items, id: \.self) { item in
                let on = isOn(item)
                Button { pick(item) } label: {
                    cell(item)
                        .foregroundColor(on ? Look.teal : Look.text2)
                        .frame(maxWidth: .infinity, minHeight: 30)
                        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.white.opacity(on ? 0.12 : 0.04)))
                        .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Look.teal.opacity(on ? 0.5 : 0), lineWidth: 1))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(help(item))
            }
        }
    }
}

/// Sparkles, stars, confetti and so on, as named tiles.
struct DecorationPicker: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 5), spacing: 6) {
            ForEach(Decoration.allCases) { d in
                let on = model.theme.decoration == d
                Button { model.theme.decoration = d } label: {
                    VStack(spacing: 5) {
                        Image(systemName: d.icon).font(.system(size: 15)).frame(height: 18)
                        Text(d.label).font(.system(size: 11))
                    }
                    .foregroundColor(on ? Look.teal : Look.text2)
                    .frame(maxWidth: .infinity).padding(.vertical, 8)
                    .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(Color.white.opacity(on ? 0.1 : 0.04)))
                    .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(Look.teal.opacity(on ? 0.55 : 0), lineWidth: 1.2))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }
}

/// The illustration styles, as chips in their own colours.
struct ArtLookPicker: View {
    let selection: ArtLook?
    let pick: (ArtLook) -> Void

    var body: some View {
        HStack(spacing: 8) {
            ForEach(ArtLook.allCases) { look in
                let on = selection == look
                let colours = look.sky.isEmpty ? [Color.white.opacity(0.35), Color.white.opacity(0.12)] : look.sky.map(\.color)
                Button { pick(look) } label: {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(LinearGradient(colors: colours, startPoint: .top, endPoint: .bottom))
                        .frame(width: 34, height: 34)
                        .overlay(Image(systemName: look == .painted ? "paintbrush.fill" : "sparkle").font(.system(size: 12)).foregroundColor(look.light.color))
                        .padding(3)
                        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(on ? Look.teal : Color.clear, lineWidth: 2))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(look == .painted ? "Painted: keeps the photo's own background" : look.label)
            }
        }
    }
}

/// The emblem's colour: a few dots and a well for any other colour.
struct InkPicker: View {
    @EnvironmentObject var model: AppModel
    var tint: Binding<Color> { Binding(get: { model.theme.tint.color }, set: { model.theme.tint = RGB($0) }) }

    var body: some View {
        HStack(spacing: 6) {
            Text("Colour").font(Typo.small).foregroundColor(Look.text3).padding(.trailing, 2)
            ForEach(inkChoices, id: \.self) { c in
                Button { model.theme.tint = c } label: {
                    Circle().fill(c.color).frame(width: 18, height: 18)
                        .padding(3)
                        .overlay(Circle().strokeBorder(model.theme.tint == c ? Look.teal : Look.hairline, lineWidth: model.theme.tint == c ? 2 : 1))
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
            }
            Swatch(color: tint).help("Any colour")
        }
    }
}

struct PicturePicker: View {
    @EnvironmentObject var model: AppModel
    let hint: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Button(model.theme.imagePath.isEmpty ? "Choose Picture…" : "Change…") { model.chooseImage() }
                    .buttonStyle(GhostButtonStyle())
                Text(model.theme.imagePath.isEmpty ? "or drop one on the window" : (model.theme.imagePath as NSString).lastPathComponent)
                    .font(Typo.small).foregroundColor(Look.text2).lineLimit(1).truncationMode(.middle)
            }
            if !model.theme.imagePath.isEmpty {
                HStack(spacing: 10) {
                    Toggle("Turn into art", isOn: Binding(get: { model.theme.art != nil }, set: { model.useArt($0 ? .night : nil) }))
                        .toggleStyle(.switch).controlSize(.mini).font(Typo.small).foregroundColor(Look.text2).fixedSize()
                    if let art = model.theme.art { ArtLookPicker(selection: art) { model.useArt($0) } }
                }
                .frame(minHeight: 40)
            }
            if let p = model.picturePalette, !model.theme.imagePath.isEmpty {
                let on = model.isPalette(p)
                Button { model.usePalette(p) } label: {
                    HStack(spacing: 8) {
                        Capsule()
                            .fill(LinearGradient(colors: p.front.map(\.color), startPoint: .leading, endPoint: .trailing))
                            .frame(width: 44, height: 16)
                            .overlay(Capsule().strokeBorder(Look.hairline))
                        Text(on ? "Using the picture's colours" : "Use the picture's colours")
                            .font(Typo.small).foregroundColor(on ? Look.teal : Look.text2)
                        if on { Image(systemName: "checkmark").font(.system(size: 10, weight: .bold)).foregroundColor(Look.teal) }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(on)
                .help("Colour the folder to match your picture")
            }
            if let hint { Text(hint).font(Typo.small).foregroundColor(Look.text3) }
        }
    }
}

// MARK: - Your image

struct ImagePage: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            PageHeader(title: "Your image", subtitle: "Turn any picture into a folder icon") { EmptyView() }
            Notice(text: explanation, icon: model.pictureBest == nil ? "lightbulb" : "wand.and.stars")
            HStack(alignment: .top, spacing: 24) {
                Button { model.chooseImage() } label: {
                    ZStack {
                        if model.imageURL != nil, let img = model.preview {
                            Image(nsImage: img).resizable().interpolation(.high).aspectRatio(contentMode: .fit).padding(24)
                        } else {
                            VStack(spacing: 10) {
                                Image(systemName: "photo.badge.plus").font(.system(size: 40)).foregroundStyle(Look.accent)
                                Text("Drop an image here").font(Typo.title)
                                Text("or click to choose one").font(Typo.small).foregroundColor(Look.text3)
                            }
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .background(RoundedRectangle(cornerRadius: 18, style: .continuous)
                                .strokeBorder(Color.white.opacity(0.16), style: StrokeStyle(lineWidth: 1.4, dash: [8, 6])))
                            .padding(18)
                        }
                    }
                    .frame(width: 320, height: 320)
                    .glass(RoundedRectangle(cornerRadius: 20, style: .continuous))
                    .contentShape(RoundedRectangle(cornerRadius: 20))
                }
                .buttonStyle(.plain)

                VStack(alignment: .leading, spacing: 10) {
                    SectionLabel(text: "Picture")
                    Text(model.imageURL?.lastPathComponent ?? "None chosen yet").font(Typo.bodyStrong).lineLimit(1).truncationMode(.middle)
                    HStack(spacing: 8) {
                        Button(model.imageURL == nil ? "Choose Image…" : "Change…") { model.chooseImage() }
                            .buttonStyle(GhostButtonStyle())
                        Button { model.exportPNG() } label: { Image(systemName: "square.and.arrow.down") }
                            .buttonStyle(IconButtonStyle())
                            .help("Save the icon as a PNG")
                            .disabled(model.imageURL == nil)
                    }
                    Rectangle().fill(Look.hairline).frame(height: 1).padding(.vertical, 6)
                    if model.pictureBest == .asIs {
                        tip("checkmark.seal", "This is already a finished icon, so it's ready to apply.")
                        Button { model.designFromPicture() } label: { Label("Put it on a folder", systemImage: "folder") }
                            .buttonStyle(GhostButtonStyle())
                            .padding(.top, 6)
                    } else if let best = model.pictureBest {
                        SectionLabel(text: "How to use it")
                        ForEach(PictureUse.allCases.filter { $0 != .asIs && ($0 != .logo || model.pictureHasLogo) }, id: \.self) { use in
                            useRow(use, best: use == best)
                            if use == .art && model.pictureUse == .art {
                                ArtLookPicker(selection: model.artLook) { model.artLook = $0 }.padding(.leading, 20)
                            }
                        }
                        Button { model.designFromPicture() } label: { Label("Change colours or style", systemImage: "paintpalette") }
                            .buttonStyle(GhostButtonStyle())
                            .padding(.top, 6)
                    } else {
                        tip("textformat", "A logo is lifted off its background and put on a matching folder.")
                        tip("photo", "A photo covers the front, centred on its subject, or becomes a piece of art.")
                        tip("app.dashed", "A finished folder icon is recognised and used whole.")
                    }
                }
                .card()
            }
        }
    }

    var explanation: String {
        guard model.pictureBest != nil else {
            return "Foicon looks at your picture and decides how to make the best folder icon from it. You can always pick another way."
        }
        switch model.pictureUse {
        case .logo: return "The logo is lifted off its background, on a folder matched to its colours."
        case .cover: return "Your picture covers the front of the folder, centred on its subject."
        case .art: return "Your photo is redrawn as an illustration, with light round the subject and a new sky. It's all done on this Mac."
        case .asIs: return "This picture is already a finished icon, so Foicon uses it whole."
        }
    }

    func useRow(_ use: PictureUse, best: Bool) -> some View {
        let on = model.pictureUse == use
        return Button { model.pictureUse = use } label: {
            HStack(spacing: 10) {
                Image(systemName: on ? "checkmark.circle.fill" : "circle").font(.system(size: 14)).foregroundColor(on ? Look.teal : Look.text3)
                Text(use.label).foregroundColor(on ? Look.text : Look.text2)
                if best { Text("Best match").font(.system(size: 10.5)).foregroundColor(Look.teal) }
                Spacer(minLength: 0)
            }
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    func tip(_ symbol: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: symbol).font(.system(size: 12)).foregroundColor(Look.teal).frame(width: 16)
            Text(text).font(Typo.small).foregroundColor(Look.text2).fixedSize(horizontal: false, vertical: true)
        }
    }
}

// MARK: - Backups

struct BackupsPage: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            PageHeader(title: "Backups",
                       subtitle: model.folder.map { "Icons \($0.lastPathComponent) had before" }
                                 ?? "Choose a folder to see its old icons") {
                Button { model.showBackups() } label: { Image(systemName: "folder") }
                    .buttonStyle(IconButtonStyle())
                    .help("Show the backups in Finder")
            }
            Notice(text: "Restoring keeps a copy of the icon the folder has now, so nothing is lost. If a restore fails, the folder keeps its icon.",
                   icon: "checkmark.shield")
            if model.folder == nil || model.backups.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "clock.arrow.circlepath").font(.system(size: 36)).foregroundStyle(Look.accent)
                    Text(model.folder == nil ? "No folder chosen" : "No backups yet").font(Typo.title)
                    Text("Foicon saves a folder's custom icon each time you replace or clear it.")
                        .font(Typo.small).foregroundColor(Look.text3)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                // a folder rarely has many backups; if it does, it scrolls with the indicators hidden
                ScrollView(showsIndicators: false) {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 14)], spacing: 14) {
                        ForEach(model.backups) { b in BackupCard(backup: b) }
                    }
                }
            }
        }
    }
}

struct BackupCard: View {
    @EnvironmentObject var model: AppModel
    let backup: IconBackup

    var body: some View {
        VStack(spacing: 8) {
            Group {
                if let img = model.backupImages[backup.id] { Image(nsImage: img).resizable().interpolation(.high).aspectRatio(contentMode: .fit) }
                else { Image(systemName: "folder.fill").font(.system(size: 40)).foregroundColor(Look.text3) }
            }
            .frame(width: 90, height: 90)
            Text(backup.date.formatted(date: .abbreviated, time: .shortened)).font(Typo.small).foregroundColor(Look.text2)
            HStack(spacing: 6) {
                Button("Restore") { model.restore(backup) }.buttonStyle(PrimaryButtonStyle(compact: true))
                Button { model.deleteBackup(backup) } label: { Image(systemName: "trash") }
                    .buttonStyle(IconButtonStyle())
                    .help("Delete this backup")
            }
        }
        .frame(maxWidth: .infinity)
        .card(padding: 16)
    }
}
