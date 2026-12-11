import SwiftUI
import Combine
import UserNotifications

@main
enum Main {
    static func main() {
        let args = CommandLine.arguments
        if args.contains("--selftest") {
            MainActor.assumeIsolated { SelfTest.run() }
        } else if let i = args.firstIndex(of: "--render-art"), i + 1 < args.count {
            MainActor.assumeIsolated { Art.render(to: URL(fileURLWithPath: args[i + 1])) }
        } else {
            BurnNotesApp.main()
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        UNUserNotificationCenter.current().delegate = self
        MainActor.assumeIsolated { Desk.shared.start() }
    }
    // A reminder slides out of the notch; the banner shows too.
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        let title = notification.request.content.title
        DispatchQueue.main.async { MainActor.assumeIsolated { Desk.shared.notch?.popup(title) } }
        completionHandler([.banner, .sound])
    }
}

/// Lives in the menu bar. Every note is its own window on the desktop.
struct BurnNotesApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @ObservedObject private var desk = Desk.shared
    @ObservedObject private var store = Desk.shared.store

    var body: some Scene {
        MenuBarExtra("Burn notes", systemImage: "flame.fill") {
            Button("Show notes") { desk.showNotes() }
                .keyboardShortcut("s")
            Button("New note") { desk.newNote() }
                .keyboardShortcut("n")
            Button(store.burned.isEmpty ? "Burned notes…" : "Burned notes (\(store.burned.count))…") { desk.showBurned() }
                .keyboardShortcut("b")
            Button("Settings…") { desk.showSettings() }
                .keyboardShortcut(",")
            Divider()
            Menu("Arrange notes") {
                Button("Tidy into a grid") { desk.arrange(.grid) }
                Button("Stack in the corner") { desk.arrange(.stack) }
                Button("Scatter") { desk.arrange(.scatter) }
            }
            Toggle("Keep notes above other windows", isOn: $desk.onTop)
            Divider()
            Text(store.notes.isEmpty ? "No notes on the desktop" :
                    "\(store.notes.count) \(store.notes.count == 1 ? "note" : "notes") on the desktop")
            if let notice = store.notice {
                Text(notice)
            }
            Divider()
            Button("Quit Burn notes") { NSApp.terminate(nil) }
                .keyboardShortcut("q")
        }
    }
}

// MARK: - Desk: one borderless window per note

/// Borderless windows can't become key by default, which would block typing.
final class NotePanel: NSPanel {
    var noteID = ""
    override var canBecomeKey: Bool { true }
}

/// Lets the first click on a note act straight away, even when another app is in front.
final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

@MainActor
final class Desk: NSObject, ObservableObject, NSWindowDelegate {
    static let shared = Desk()

    /// The note sits inside a transparent margin so its shadow, tilt, sparks and smoke have room.
    static let margin = EdgeInsets(top: 80, leading: 40, bottom: 40, trailing: 40)

    enum Arrangement { case grid, stack, scatter }

    let store = Store()
    let settings = AppSettings.shared
    private(set) var notch: NotchController?
    private var windows: [String: NotePanel] = [:]
    private var dropping: Set<String> = []
    private var watchers: [AnyCancellable] = []
    private var settingsWindow: NSWindow?

    @Published var onTop = UserDefaults.standard.bool(forKey: "onTop") {
        didSet {
            UserDefaults.standard.set(onTop, forKey: "onTop")
            windows.values.forEach { $0.level = level }
        }
    }

    /// Desktop level: above the wallpaper and icons, below every app window.
    private var level: NSWindow.Level {
        onTop ? .floating : NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
    }

    func panel(_ id: String) -> NotePanel? { windows[id] }

    var dragging: String?
    private let flutterer = Flutterer()
    private var peeking = false

    /// Brings every note in front of your windows. They sink back to the desktop when you click into another app.
    func showNotes(focus id: String? = nil) {
        peeking = true
        NSApp.activate(ignoringOtherApps: true)
        for window in windows.values {
            window.level = .floating
            window.orderFrontRegardless()
        }
        if let id { windows[id]?.makeKeyAndOrderFront(nil) }
    }

    private func endPeek() {
        guard peeking else { return }
        peeking = false
        windows.values.forEach { $0.level = level }
    }

    func windowSize(for note: Note) -> CGSize {
        let s = settings.size(of: note)
        return CGSize(width: s.width + Self.margin.leading + Self.margin.trailing,
                      height: s.height + Self.margin.top + Self.margin.bottom)
    }

    func start() {
        if store.notes.isEmpty && !UserDefaults.standard.bool(forKey: "welcomed") {
            store.create(title: "This is a burn note. Type anything. When it’s done, hover and hit the flame.")
            UserDefaults.standard.set(true, forKey: "welcomed")
        }
        HotKeys.register()
        flutterer.start(papers: { [weak self] in
            guard let self else { return [] }
            let m = Self.margin
            return self.windows.compactMap { id, w in
                id == self.dragging ? nil : (id, CGRect(x: w.frame.minX + m.leading, y: w.frame.minY + m.bottom,
                                                        width: w.frame.width - m.leading - m.trailing,
                                                        height: w.frame.height - m.top - m.bottom))
            }
        }, enabled: { [weak self] in self?.settings.flutter ?? false })
        watchers.append(store.$notes.sink { [weak self] notes in self?.sync(notes) })
        watchers.append(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)
            .sink { [weak self] _ in MainActor.assumeIsolated { self?.endPeek() } })
        // A new default size reaches every note that hasn't been resized by hand.
        watchers.append(settings.$sizePreset.dropFirst().sink { [weak self] _ in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.fitWindows() } }
        })
        watchers.append(settings.$showNotch.sink { [weak self] show in self?.showNotch(show) })
    }

    private func showNotch(_ show: Bool) {
        if show && notch == nil {
            notch = NotchController(store: store,
                                    onNew: { [weak self] text in self?.newNote(title: text, fromNotch: true) },
                                    onGallery: { [weak self] in self?.showBurned() })
        }
        notch?.setVisible(show)
    }

    func newNote(title: String = "", fromNotch: Bool = false) {
        if fromNotch {
            // Lands below the notch, a little off-centre, so it looks dropped rather than placed.
            let point = notch?.dropPoint ?? CGPoint(x: NSScreen.main?.frame.midX ?? 600, y: NSScreen.main?.frame.maxY ?? 900)
            let size = (SizePreset(rawValue: settings.sizePreset) ?? .medium).size
            let x = point.x - size.width / 2 - Self.margin.leading + .random(in: -180...180)
            let y = point.y - 60 - size.height - Self.margin.bottom - .random(in: 0...120)
            dropNext = true
            store.create(title: title, x: x, y: y)
            return
        }
        let note = store.create(title: title)
        NSApp.activate(ignoringOtherApps: true)
        windows[note.id]?.makeKeyAndOrderFront(nil)
    }

    private var dropNext = false

    private func sync(_ notes: [Note]) {
        let ids = Set(notes.map(\.id))
        for (id, window) in windows where !ids.contains(id) {
            window.close()
            windows[id] = nil
            flutterer.forget(id)
        }
        for note in notes {
            if let window = windows[note.id] {
                fit(window, to: note)
            } else {
                open(note, drop: dropNext)
                dropNext = false
            }
        }
    }

    private func fitWindows() { store.notes.forEach { if let w = windows[$0.id] { fit(w, to: $0) } } }

    /// Resizes a note's window around its new size, keeping the top-left corner still.
    private func fit(_ window: NotePanel, to note: Note) {
        let want = windowSize(for: note)
        guard window.frame.size != want else { return }
        var frame = window.frame
        frame.origin.y += frame.height - want.height
        frame.size = want
        window.setFrame(frame, display: true)
    }

    private func open(_ note: Note, drop: Bool) {
        let target = NSRect(origin: origin(for: note), size: windowSize(for: note))
        let panel = NotePanel(contentRect: target, styleMask: [.borderless], backing: .buffered, defer: false)
        panel.noteID = note.id
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.isReleasedWhenClosed = false
        panel.level = level
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]

        let id = note.id
        let host = FirstMouseHostingView(rootView: AnyView(
            NoteView(id: id, onBurned: { [weak self] in self?.store.burn(id) }, flutter: flutterer.state(id))
                .environmentObject(store)
                .environmentObject(settings)
                .preferredColorScheme(.light)
        ))
        host.sizingOptions = []
        panel.contentView = host
        windows[id] = panel

        if drop, let notch {
            // Falls out of the notch: starts tucked under it, then drops with a small overshoot.
            let p = notch.dropPoint
            panel.setFrame(NSRect(x: p.x - target.width / 2, y: p.y - target.height + Self.margin.top,
                                  width: target.width, height: target.height), display: false)
            panel.alphaValue = 0
            panel.orderFrontRegardless()
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0.01 : 0.6
                ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.3, 1.25, 0.5, 1)
                panel.animator().setFrame(target, display: true)
                panel.animator().alphaValue = 1
            }
        } else {
            panel.orderFrontRegardless()
        }
        panel.delegate = self
    }

    private func origin(for note: Note) -> CGPoint {
        let size = windowSize(for: note)
        if let x = note.x, let y = note.y {
            let saved = CGRect(origin: CGPoint(x: x, y: y), size: size)
            if NSScreen.screens.contains(where: { $0.visibleFrame.intersects(saved) }) { return saved.origin }
        }
        // New or off-screen: cascade down from the top-right of the main screen.
        let area = (NSScreen.main ?? NSScreen.screens[0]).visibleFrame
        let step = CGFloat(windows.count % 8) * 28
        return CGPoint(x: area.maxX - size.width - step,
                       y: area.maxY - size.height + Self.margin.top - 24 - step)
    }

    // MARK: layouts

    func arrange(_ how: Arrangement) {
        let area = (NSScreen.main ?? NSScreen.screens[0]).visibleFrame
        let m = Self.margin
        let gap: CGFloat = 20
        var x = area.minX + gap, top = area.maxY - gap, rowHeight: CGFloat = 0
        var frames: [(NotePanel, NSRect)] = []

        for (i, note) in store.notes.enumerated() {
            guard let window = windows[note.id] else { continue }
            let paper = settings.size(of: note)
            let size = window.frame.size
            let paperTopLeft: CGPoint
            switch how {
            case .grid:
                if x + paper.width > area.maxX - gap, x > area.minX + gap {
                    x = area.minX + gap
                    top -= rowHeight + gap
                    rowHeight = 0
                }
                paperTopLeft = CGPoint(x: x, y: top)
                x += paper.width + gap
                rowHeight = max(rowHeight, paper.height)
            case .stack:
                let step = CGFloat(i) * 16
                paperTopLeft = CGPoint(x: area.maxX - gap - paper.width - step, y: area.maxY - gap - step)
            case .scatter:
                paperTopLeft = CGPoint(x: .random(in: area.minX...max(area.minX, area.maxX - paper.width)),
                                       y: .random(in: min(area.maxY, area.minY + paper.height)...area.maxY))
            }
            let frame = NSRect(x: paperTopLeft.x - m.leading, y: paperTopLeft.y + m.top - size.height,
                               width: size.width, height: size.height)
            frames.append((window, frame))
        }
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0.01 : 0.5
            ctx.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            for (window, frame) in frames { window.animator().setFrame(frame, display: true) }
        } completionHandler: {
            MainActor.assumeIsolated {
                for (window, frame) in frames { self.store.move(window.noteID, x: frame.origin.x, y: frame.origin.y) }
            }
        }
    }

    // MARK: windows

    let settingsUI = SettingsUI()

    /// The gallery of burned notes lives in Settings, so nothing is gone for good until you say so.
    func showBurned() { showSettings(.burned) }

    func showSettings(_ tab: SettingsUI.Tab = .general) {
        settingsUI.tab = tab
        if settingsWindow == nil {
            settingsWindow = Self.window("Burn notes", size: CGSize(width: 900, height: 680),
                                         content: SettingsView(ui: settingsUI).environmentObject(store).environmentObject(settings)
                                            .environmentObject(self))
        }
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }

    private static func window<V: View>(_ title: String, size: CGSize, content: V) -> NSWindow {
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                              backing: .buffered, defer: false)
        window.title = title
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.isReleasedWhenClosed = false
        window.minSize = NSSize(width: 560, height: 440)
        window.contentView = NSHostingView(rootView: content.preferredColorScheme(.light))
        window.center()
        return window
    }

    func windowDidMove(_ notification: Notification) {
        guard let panel = notification.object as? NotePanel, panel.noteID != dragging else { return }
        store.move(panel.noteID, x: panel.frame.origin.x, y: panel.frame.origin.y)
    }
}

// MARK: - Palette (from the HTML version)

extension Color {
    init(hex: UInt32) {
        self.init(.sRGB, red: Double((hex >> 16) & 0xff) / 255, green: Double((hex >> 8) & 0xff) / 255,
                  blue: Double(hex & 0xff) / 255)
    }
}

enum Palette {
    static let card = Color(hex: 0xfff9ec)
    static let paperTop = Color(hex: 0xfbf0c6)
    static let paper = Color(hex: 0xf6e3a3)
    static let ink = Color(hex: 0x2a2118)       // 13.2:1 on paper
    static let inkSoft = Color(hex: 0x5a4c3d)   // 6.4:1 on paper
    static let accent = Color(hex: 0xa3471c)
    static let shadow = Color(hex: 0x3c280a)
    static let page = Color(hex: 0xefe7d9)
}

enum RemindOption {
    static let all: [(label: String, minutes: Int?)] = [
        ("No reminder", nil), ("At due time", 0), ("15 min before", 15), ("1 hour before", 60), ("1 day before", 1440),
    ]
    static func label(for minutes: Int?) -> String {
        all.first { $0.minutes == minutes }?.label ?? "No reminder"
    }
}

// MARK: - Styles

struct TightLabel: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 5) { configuration.icon; configuration.title }
    }
}

struct InkButton: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .semibold))
            .labelStyle(TightLabel())
            // 2pt less on the icon side so the label reads centred.
            .padding(.leading, 10)
            .padding(.trailing, 12)
            .frame(height: 30)
            .foregroundStyle(Palette.card)
            .background(Palette.ink.opacity(configuration.isPressed ? 0.8 : 1),
                        in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .contentShape(Rectangle())
    }
}

final class Hover: ObservableObject { @Published var on = false }

struct IconButton: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { Styled(configuration: configuration) }

    private struct Styled: View {
        let configuration: Configuration
        @StateObject private var hover = Hover()

        var body: some View {
            configuration.label
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Palette.ink)
                .frame(width: 30, height: 30)
                .background(Palette.ink.opacity(configuration.isPressed ? 0.16 : (hover.on ? 0.09 : 0)), in: Circle())
                .contentShape(Circle())
                .onHover { hover.on = $0 }
        }
    }
}
