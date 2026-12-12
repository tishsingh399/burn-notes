import SwiftUI
import AppKit

// The notch island. Ideas borrowed from PixelPerch (github.com/Rover1218/PixelPerch, MIT):
// a hanging island with curved shoulders, a fixed window with room for every size so it never
// jumps, clicks passing through while closed, and a short hover before it opens.

@MainActor
final class NotchModel: ObservableObject {
    enum Mode: Equatable { case closed, open, popup(String) }

    @Published var mode: Mode = .closed
    @Published var draft = ""
    @Published var pluck: CGPoint?        // where a note being pulled off the pad is, in the island's frame
    @Published var plucking = false
    @Published var burning: [String: Date] = [:]
    @Published var notchWidth: CGFloat = 185
    @Published var notchHeight: CGFloat = 32
    var sims: [String: BurnSim] = [:]

    static let ear: CGFloat = 50          // island past each side of the notch
    nonisolated static let shoulder: CGFloat = 10     // curve where the island meets the top edge
    static let openSize = CGSize(width: 560, height: 222)
    static let frameSize = CGSize(width: 620, height: 300)

    func size(_ mode: Mode) -> CGSize {
        switch mode {
        case .closed: return CGSize(width: notchWidth + 2 * Self.ear, height: notchHeight)
        case .open: return Self.openSize
        case .popup: return CGSize(width: max(notchWidth + 2 * Self.ear, 400), height: notchHeight + 50)
        }
    }
}

@MainActor
final class NotchController {
    let model = NotchModel()
    private let panel: NotePanel
    private var timer: Timer?
    private var hoverSince: Date?
    private var awaySince: Date?
    private var popupTask: Task<Void, Never>?
    private var centerX: CGFloat = 0
    private var screenTop: CGFloat = 0

    init(store: Store, onNew: @escaping (String) -> Void, onPluck: @escaping (CGPoint) -> Void, onGallery: @escaping () -> Void) {
        panel = NotePanel(contentRect: NSRect(origin: .zero, size: NotchModel.frameSize),
                          styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        panel.ignoresMouseEvents = true
        panel.isReleasedWhenClosed = false

        let model = model
        let host = NSHostingView(rootView: NotchView(
            model: model,
            onBurn: { [weak self] id in self?.burn(id, store: store) },
            onNew: onNew,
            onPluck: { [weak self] point in
                guard let self else { return }
                self.close()
                // Clicked, or let go over the island: land just under the notch instead.
                let below = self.screenTop - self.model.notchHeight - 40
                let p = point ?? CGPoint(x: self.centerX, y: below)
                onPluck(CGPoint(x: p.x, y: min(p.y, below)))
            },
            onGallery: { [weak self] in self?.close(); onGallery() }
        ).environmentObject(store))
        host.sizingOptions = []
        panel.contentView = host

        place()
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                               object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.place() }
        }
        timer = Timer.scheduledTimer(withTimeInterval: 1.0 / 30, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
    }

    func setVisible(_ visible: Bool) {
        if visible { panel.orderFrontRegardless() } else { close(); panel.orderOut(nil) }
    }

    /// Where a note leaving the notch starts: centred, just under it.
    var dropPoint: CGPoint { CGPoint(x: centerX, y: screenTop - model.notchHeight) }

    private var screen: NSScreen {
        NSScreen.screens.first { $0.safeAreaInsets.top > 0 } ?? NSScreen.main ?? NSScreen.screens[0]
    }

    private func place() {
        let s = screen
        if s.safeAreaInsets.top > 0, let left = s.auxiliaryTopLeftArea, let right = s.auxiliaryTopRightArea {
            model.notchWidth = right.minX - left.maxX
            model.notchHeight = s.safeAreaInsets.top
            centerX = s.frame.minX + (left.maxX + right.minX) / 2
        } else {
            // No notch: float the island in the middle of the menu bar.
            model.notchWidth = 150
            model.notchHeight = max(s.frame.maxY - s.visibleFrame.maxY, 24)
            centerX = s.frame.midX
        }
        screenTop = s.frame.maxY
        let size = NotchModel.frameSize
        panel.setFrame(NSRect(x: centerX - size.width / 2, y: screenTop - size.height,
                              width: size.width, height: size.height), display: true)
        panel.orderFrontRegardless()
    }

    private func islandRect(_ mode: NotchModel.Mode) -> NSRect {
        let size = model.size(mode)
        return NSRect(x: centerX - size.width / 2, y: screenTop - size.height, width: size.width, height: size.height)
    }

    private func tick() {
        let mouse = NSEvent.mouseLocation
        let now = Date()
        if model.mode == .open {
            let busy = !model.burning.isEmpty || model.plucking || (panel.isKeyWindow && !model.draft.isEmpty)
            if busy || islandRect(.open).insetBy(dx: -24, dy: -24).contains(mouse) {
                awaySince = nil
            } else {
                awaySince = awaySince ?? now
                if now.timeIntervalSince(awaySince!) > 0.35 { close() }
            }
        } else if islandRect(.closed).insetBy(dx: -4, dy: -4).contains(mouse) {
            hoverSince = hoverSince ?? now
            if now.timeIntervalSince(hoverSince!) > 0.6 { open() } // long enough that passing the cursor by does not open it
        } else {
            hoverSince = nil
        }
    }

    private func setMode(_ mode: NotchModel.Mode) {
        let reduce = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        withAnimation(reduce ? .easeOut(duration: 0.15) : .spring(duration: 0.4, bounce: 0.25)) { model.mode = mode }
    }

    func open() {
        hoverSince = nil
        popupTask?.cancel()
        setMode(.open)
        panel.ignoresMouseEvents = false
    }

    func close() {
        awaySince = nil
        guard model.mode == .open else { return }
        setMode(.closed)
        panel.ignoresMouseEvents = true
        if panel.isKeyWindow { panel.resignKey() }
    }

    /// A reminder slides out of the notch for a few seconds.
    func popup(_ text: String) {
        guard model.mode != .open else { return }
        popupTask?.cancel()
        setMode(.popup(text))
        popupTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(5))
            guard let self, !Task.isCancelled, case .popup = self.model.mode else { return }
            self.setMode(.closed)
        }
    }

    /// The incinerator: the mini sticky burns inside the island, then the note goes to the archive.
    private func burn(_ id: String, store: Store) {
        guard model.burning[id] == nil else { return }
        let reduce = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        model.sims[id] = BurnSim(seed: UInt64(id.stableHash))
        model.burning[id] = .now
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(reduce ? 0.5 : BurnSim.duration + 0.2))
            store.burn(id)
            self?.model.burning[id] = nil
            self?.model.sims[id] = nil
        }
    }
}

// MARK: - Shape

/// The island: flat top on the screen edge, concave shoulders, rounded bottom corners.
struct NotchShape: Shape {
    var width: CGFloat
    var height: CGFloat
    var radius: CGFloat
    var shoulder: CGFloat = NotchModel.shoulder

    var animatableData: AnimatablePair<AnimatablePair<CGFloat, CGFloat>, CGFloat> {
        get { AnimatablePair(AnimatablePair(width, height), radius) }
        set { width = newValue.first.first; height = newValue.first.second; radius = newValue.second }
    }

    func path(in rect: CGRect) -> Path {
        let x0 = rect.midX - width / 2, x1 = rect.midX + width / 2
        let top = rect.minY, bottom = top + height
        let r = min(radius, height / 2, width / 2)
        let s = min(shoulder, height - r)
        var p = Path()
        p.move(to: CGPoint(x: x0 - s, y: top))
        p.addQuadCurve(to: CGPoint(x: x0, y: top + s), control: CGPoint(x: x0, y: top))
        p.addLine(to: CGPoint(x: x0, y: bottom - r))
        p.addQuadCurve(to: CGPoint(x: x0 + r, y: bottom), control: CGPoint(x: x0, y: bottom))
        p.addLine(to: CGPoint(x: x1 - r, y: bottom))
        p.addQuadCurve(to: CGPoint(x: x1, y: bottom - r), control: CGPoint(x: x1, y: bottom))
        p.addLine(to: CGPoint(x: x1, y: top + s))
        p.addQuadCurve(to: CGPoint(x: x1 + s, y: top), control: CGPoint(x: x1, y: top))
        p.closeSubpath()
        return p
    }
}

// MARK: - Views

struct NotchView: View {
    @ObservedObject var model: NotchModel
    let onBurn: (String) -> Void
    let onNew: (String) -> Void
    let onPluck: (CGPoint?) -> Void
    let onGallery: () -> Void

    @EnvironmentObject private var store: Store
    @FocusState private var fieldFocused: Bool

    private var size: CGSize { model.size(model.mode) }
    private var radius: CGFloat { model.mode == .closed ? 10 : 24 }
    private var overdue: Bool { store.notes.contains { ($0.dueAt ?? .distantFuture) < .now } }

    var body: some View {
        ZStack(alignment: .top) {
            NotchShape(width: size.width, height: size.height, radius: radius)
                .fill(Color.black)
            content
                .frame(width: size.width, height: size.height, alignment: .top)
                .clipShape(NotchShape(width: size.width, height: size.height, radius: radius))
        }
        .frame(width: NotchModel.frameSize.width, height: NotchModel.frameSize.height, alignment: .top)
        .overlay(alignment: .topLeading) {
            if let p = model.pluck {
                RoundedRectangle(cornerRadius: 3).fill(Color(hex: 0xfbf0c6))
                    .frame(width: 56, height: 56)
                    .shadow(color: .black.opacity(0.3), radius: 4, y: 2)
                    .rotationEffect(.degrees(-4))
                    .position(p)
                    .allowsHitTesting(false)
            }
        }
        .coordinateSpace(name: "notchFrame")
        .preferredColorScheme(.dark)
    }

    /// A pad of stickies. Drag one off to place it, or click for one under the notch.
    private var pad: some View {
        ZStack {
            ForEach(0..<3) { i in
                RoundedRectangle(cornerRadius: 3)
                    .fill(Color(hex: i == 2 ? 0xfbf0c6 : 0xf6e3a3))
                    .frame(width: 26, height: 26)
                    .offset(x: CGFloat(2 - i) * 2, y: CGFloat(2 - i) * 2)
            }
        }
        .frame(width: 36, height: 36)
        .contentShape(Rectangle())
        .help("Drag a note off the pad, or click for a new one")
        .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .named("notchFrame"))
            .onChanged { v in
                model.plucking = true
                model.pluck = hypot(v.translation.width, v.translation.height) > 6 ? v.location : nil
            }
            .onEnded { v in
                let moved = hypot(v.translation.width, v.translation.height) > 6
                model.pluck = nil
                model.plucking = false
                onPluck(moved ? NSEvent.mouseLocation : nil)
            })
        .accessibilityElement()
        .accessibilityLabel("New sticky note")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { onPluck(nil) }
    }

    @ViewBuilder private var content: some View {
        switch model.mode {
        case .closed:
            ears
        case .popup(let text):
            VStack(spacing: 0) {
                ears
                HStack(spacing: 8) {
                    Image(systemName: "bell.fill").foregroundStyle(Color(hex: 0xf0a03a))
                    Text(text).lineLimit(1)
                }
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.white)
                .padding(.horizontal, 20)
                .frame(maxHeight: .infinity)
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Reminder: \(text)")
        case .open:
            openPanel
        }
    }

    /// What shows either side of the notch: a live ember and the note count.
    private var ears: some View {
        HStack(spacing: 0) {
            Ember(hot: overdue, lit: !store.notes.isEmpty)
                .frame(width: NotchModel.ear)
            Spacer(minLength: model.notchWidth)
            Text("\(store.notes.count)")
                .font(.system(size: 13, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.white.opacity(store.notes.isEmpty ? 0.4 : 0.85))
                .frame(width: NotchModel.ear)
                .accessibilityLabel("\(store.notes.count) notes on the desktop")
        }
        .frame(height: model.notchHeight)
    }

    private var openPanel: some View {
        VStack(alignment: .leading, spacing: 12) {
            // The top band sits either side of the camera.
            HStack(spacing: 0) {
                Label("Burn notes", systemImage: "flame.fill")
                    .labelStyle(TightLabel())
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.9))
                Spacer(minLength: model.notchWidth + 16)
                Button("Show all") { Desk.shared.showNotes() }
                    .buttonStyle(.plain)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Color(hex: 0xf0a03a))
                    .help("Bring your notes in front of your windows")
                    .padding(.trailing, 12)
                Button(store.burned.isEmpty ? "Burned" : "Burned (\(store.burned.count))", action: onGallery)
                    .buttonStyle(.plain)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.white.opacity(0.6))
                    .help("Open the burned notes gallery")
            }
            .frame(height: model.notchHeight)

            if store.notes.isEmpty {
                Text("Nothing on the desk. Write one below and it drops onto your desktop.")
                    .font(.system(size: 13))
                    .foregroundStyle(.white.opacity(0.55))
                    .frame(maxWidth: .infinity, minHeight: 100)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 12) {
                        ForEach(store.notes) { note in
                            MiniSticky(note: note, burnStart: model.burning[note.id], sim: model.sims[note.id],
                                       onBurn: { onBurn(note.id) })
                                .onTapGesture { Desk.shared.showNotes(focus: note.id) }
                                .help("Show this note")
                        }
                    }
                    .padding(.vertical, 2)
                }
                .frame(height: 104)
            }

            HStack(spacing: 8) {
            pad
            HStack(spacing: 8) {
                Image(systemName: "plus").foregroundStyle(.white.opacity(0.5))
                TextField("New note, then Return", text: $model.draft)
                    .textFieldStyle(.plain)
                    .foregroundStyle(.white)
                    .focused($fieldFocused)
                    .onSubmit(submit)
                    .accessibilityLabel("New note")
                Text("↩").foregroundStyle(.white.opacity(model.draft.isEmpty ? 0.2 : 0.6))
            }
            .font(.system(size: 13))
            .padding(.horizontal, 12)
            .frame(height: 36)
            // Inner 12 = outer 24 - 12 inset.
            .background(Color.white.opacity(fieldFocused ? 0.14 : 0.08),
                        in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 12)
    }

    private func submit() {
        let text = model.draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        model.draft = ""
        onNew(text)
    }
}

/// The ember beside the notch. Holds still; glows brighter when a note is overdue.
struct Ember: View {
    let hot: Bool
    let lit: Bool

    var body: some View {
        Image(systemName: "flame.fill")
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(LinearGradient(colors: [Color(hex: 0xfbe08a), Color(hex: 0xf0a03a), Color(hex: 0xc2561a)],
                                            startPoint: .top, endPoint: .bottom))
            .shadow(color: Color(hex: 0xf0a03a).opacity(lit ? (hot ? 0.9 : 0.35) : 0), radius: hot ? 8 : 4)
            .opacity(lit ? 1 : 0.35)
            .accessibilityLabel(hot ? "A note is overdue" : (lit ? "Notes waiting" : "No notes"))
    }
}

/// A note in the open island. The flame burns it right there.
struct MiniSticky: View {
    let note: Note
    let burnStart: Date?
    let sim: BurnSim?
    let onBurn: () -> Void
    @StateObject private var hover = Hover()

    private let size = CGSize(width: 124, height: 100)

    var body: some View {
        Group {
            if let start = burnStart, let sim {
                TimelineView(.animation) { context in
                    let f = sim.frame(at: context.date, start: start, size: size)
                    card
                        .overlay(Image(decorative: f.char, scale: 1).resizable().interpolation(.high))
                        .mask(Image(decorative: f.mask, scale: 1).resizable().interpolation(.high))
                        .overlay(Image(decorative: f.rim, scale: 1).resizable().interpolation(.high))
                        .overlay(Image(decorative: f.rim, scale: 1).resizable().interpolation(.high)
                            .blur(radius: 4).opacity(0.8).blendMode(.plusLighter))
                        .overlay {
                            Sparks(particles: f.particles, margin: EdgeInsets(top: 30, leading: 10, bottom: 0, trailing: 10))
                                .allowsHitTesting(false)
                        }
                }
                .allowsHitTesting(false)
            } else {
                card
            }
        }
        .frame(width: size.width, height: size.height)
        .onHover { hover.on = $0 }
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(note.title.isEmpty ? "Empty note" : note.title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(note.title.isEmpty ? Palette.inkSoft : Palette.ink)
                .lineLimit(4)
                .frame(maxWidth: .infinity, alignment: .leading)
            Spacer(minLength: 0)
            HStack {
                if let due = note.dueAt {
                    Image(systemName: due < .now ? "exclamationmark.circle.fill" : "clock")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(due < .now ? Palette.accent : Palette.inkSoft)
                }
                Spacer()
                Button(action: onBurn) {
                    Image(systemName: "flame.fill")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Palette.card)
                        .frame(width: 24, height: 24)
                        .background(Palette.ink, in: Circle())
                }
                .buttonStyle(.plain)
                .opacity(hover.on ? 1 : 0.0)
                .help("Burn it")
                .accessibilityLabel("Burn: \(note.title)")
            }
        }
        .padding(EdgeInsets(top: 10, leading: 10, bottom: 6, trailing: 6))
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .background(LinearGradient(colors: [Palette.paperTop, Palette.paper], startPoint: .top, endPoint: .bottom),
                    in: RoundedRectangle(cornerRadius: 4, style: .continuous))
    }
}
