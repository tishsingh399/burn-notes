import SwiftUI

/// @State is a macro the Command Line Tools can't expand, so per-note view state lives here.
final class NoteUI: ObservableObject {
    @Published var hovering = false
    @Published var showDue = false
    @Published var showStyle = false
    @Published var drawing = false
    @Published var pen = PenColor.ink.rawValue
    @Published var liveStroke: [CGPoint] = []
    @Published var draftDue = Date()
    @Published var burnStart: Date?
    var sim: BurnSim?
    var resizeStart: (mouse: CGPoint, size: CGSize)?
    var dragStart: (mouse: CGPoint, origin: CGPoint)?
}

/// One sticky on the desktop.
struct NoteView: View {
    let id: String
    let onBurned: () -> Void
    @ObservedObject var flutter: FlutterState

    @EnvironmentObject private var store: Store
    @EnvironmentObject private var settings: AppSettings
    @StateObject private var ui = NoteUI()
    @FocusState private var focused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var note: Note { store.note(id) ?? Note(id: id, title: "") }
    private var size: CGSize { settings.size(of: note) }
    private var controlsShown: Bool { (ui.hovering || focused || ui.showDue || ui.showStyle) && !ui.drawing }
    private var tilt: Double { Double(id.stableHash % 50) / 10 - 2.5 }
    private var springy: Bool { settings.playful && !reduceMotion && ui.burnStart == nil }

    var body: some View {
        burnable
            .rotationEffect(.degrees(flutter.angle), anchor: .top)   // swings from its tape
            .rotationEffect(.degrees(springy && !ui.hovering ? tilt : 0))
            .scaleEffect(springy && ui.hovering && !ui.drawing ? 1.025 : 1)
            .animation(springy ? .spring(duration: 0.4, bounce: 0.5) : nil, value: ui.hovering)
            .frame(width: size.width, height: size.height)
            .padding(Desk.margin)
            .onHover { ui.hovering = $0 }
            .onAppear { if note.title.isEmpty { focused = true } }
            .onReceive(NotificationCenter.default.publisher(for: .burnNote)) { if $0.object as? String == id { burn() } }
    }

    // MARK: burn

    @ViewBuilder private var burnable: some View {
        if let start = ui.burnStart {
            TimelineView(.animation) { context in
                if reduceMotion {
                    paper.shadowed.opacity(max(0, 1 - context.date.timeIntervalSince(start) / 0.5))
                } else if let sim = ui.sim {
                    let frame = sim.frame(at: context.date, start: start, size: size)
                    paper
                        .overlay(Image(decorative: frame.char, scale: 1).resizable().interpolation(.high))
                        .mask(Image(decorative: frame.mask, scale: 1).resizable().interpolation(.high))
                        .shadowed
                        .overlay(Image(decorative: frame.rim, scale: 1).resizable().interpolation(.high))
                        .overlay(Image(decorative: frame.rim, scale: 1).resizable().interpolation(.high)
                            .blur(radius: 5).opacity(0.75).blendMode(.plusLighter))
                        .overlay { Sparks(particles: frame.particles, margin: Desk.margin).allowsHitTesting(false) }
                }
            }
            .allowsHitTesting(false)
        } else {
            paper.shadowed
        }
    }

    private func burn() {
        guard ui.burnStart == nil else { return }
        focused = false
        ui.showDue = false
        ui.showStyle = false
        ui.drawing = false
        ui.sim = BurnSim(seed: UInt64(id.stableHash))
        ui.burnStart = .now
        Reminders.cancel(id)
        let wait = reduceMotion ? 0.55 : BurnSim.duration + 0.5
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(wait))
            onBurned()
        }
    }

    // MARK: paper

    private var paper: some View {
        TimelineView(.periodic(from: .now, by: 30)) { context in
            ZStack(alignment: .topLeading) {
                settings.color(of: note).gradient
                    .opacity(settings.opacity(of: note))
                // The empty paper is the handle: drag it to move the note, click it to type.
                Color.white.opacity(0.001)
                    .gesture(moveGesture)
                    .onTapGesture { focused = true }
                StrokesView(strokes: note.strokes ?? [], live: ui.liveStroke, liveColor: ui.pen)
                text(now: context.date)
                stickers
                if ui.drawing { drawingLayer }
                resizeGrip
            }
            .frame(width: size.width, height: size.height)
            .overlay(alignment: .top) {
                TapeView(style: settings.tape(of: note), tint: settings.tint(of: note))
                    .rotationEffect(.degrees(Double(id.stableHash % 7) - 3))
                    .offset(y: -9)
                    .accessibilityHidden(true)
            }
        }
    }

    private func text(now: Date) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            TextField("Write a note…", text: Binding(get: { note.title }, set: { store.setTitle(id, $0) }),
                      axis: .vertical)
                .textFieldStyle(.plain)
                .font(.system(size: size.width < 200 ? 15 : 17, weight: .semibold))
                .lineSpacing(3)
                .lineLimit(1...12)
                .foregroundStyle(Palette.ink)
                .focused($focused)
                .onExitCommand { focused = false }
                .accessibilityLabel("Note")
                // Until you click in, the text lets clicks through so the whole note drags.
                .allowsHitTesting(focused && !ui.drawing)

            if let due = note.dueAt { dueLabel(due, now: now) }

            Spacer(minLength: 0)

            HStack(spacing: 2) {
                Button(action: burn) { Label("Done", systemImage: "flame.fill") }
                    .buttonStyle(InkButton())
                    .accessibilityLabel("Done, burn this note")
                    .help("Done. Burn it")
                Spacer(minLength: 0)
                Button { Desk.askClaude(about: note.title) } label: { Image(systemName: "sparkle") }
                    .buttonStyle(IconButton())
                    .accessibilityLabel("Ask Claude about this note")
                    .help("Ask Claude about this note")
                    .disabled(note.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                styleButton
                dueButton
                if note.dueAt != nil { remindMenu }
            }
            .opacity(controlsShown ? 1 : 0)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: controlsShown)
        }
        .padding(EdgeInsets(top: 30, leading: 20, bottom: 14, trailing: 14))
    }

    private func dueLabel(_ due: Date, now: Date) -> some View {
        let overdue = due < now
        return HStack(spacing: 8) {
            Label(overdue ? "Overdue · \(Format.due(due))" : Format.due(due),
                  systemImage: overdue ? "exclamationmark.circle.fill" : "clock")
                .foregroundStyle(overdue ? Palette.accent : Palette.inkSoft)
                .fontWeight(overdue ? .semibold : .regular)
            if note.remindAt != nil {
                Image(systemName: "bell.fill")
                    .foregroundStyle(Palette.inkSoft)
                    .accessibilityLabel("Reminder set")
            }
        }
        .font(.system(size: 13))
        .labelStyle(TightLabel())
    }

    // MARK: stickers

    private var stickers: some View {
        ForEach(note.stickers ?? []) { sticker in
            Text(sticker.emoji)
                .font(.system(size: 34 * sticker.scale))
                .rotationEffect(.degrees(sticker.rotation))
                .shadow(color: Palette.shadow.opacity(0.18), radius: 1, y: 1)
                .position(x: sticker.x * size.width, y: sticker.y * size.height)
                .gesture(DragGesture().onChanged { drag in
                    updateSticker(sticker.id) {
                        $0.x = min(max(drag.location.x / size.width, 0.05), 0.95)
                        $0.y = min(max(drag.location.y / size.height, 0.05), 0.95)
                    }
                })
                .contextMenu {
                    Button("Bigger") { updateSticker(sticker.id) { $0.scale = min($0.scale + 0.25, 2.5) } }
                    Button("Smaller") { updateSticker(sticker.id) { $0.scale = max($0.scale - 0.25, 0.5) } }
                    Button("Tilt") { updateSticker(sticker.id) { $0.rotation += 15 } }
                    Divider()
                    Button("Remove sticker") { store.restyle(id) { $0.stickers?.removeAll { $0.id == sticker.id } } }
                }
                .allowsHitTesting(!ui.drawing)
                .accessibilityLabel("Sticker \(sticker.emoji)")
        }
    }

    private func updateSticker(_ stickerID: String, _ change: (inout Sticker) -> Void) {
        store.restyle(id) { note in
            guard let i = note.stickers?.firstIndex(where: { $0.id == stickerID }) else { return }
            change(&note.stickers![i])
        }
    }

    private func addSticker(_ emoji: String) {
        let sticker = Sticker(emoji: emoji, x: .random(in: 0.2...0.8), y: .random(in: 0.35...0.75),
                              rotation: .random(in: -18...18))
        store.restyle(id) { $0.stickers = ($0.stickers ?? []) + [sticker] }
    }

    // MARK: drawing

    private var drawingLayer: some View {
        ZStack(alignment: .top) {
            Color.white.opacity(0.001)
                .gesture(DragGesture(minimumDistance: 0)
                    .onChanged { ui.liveStroke.append($0.location) }
                    .onEnded { _ in commitStroke() })
            HStack(spacing: 6) {
                ForEach(PenColor.allCases) { pen in
                    Button { ui.pen = pen.rawValue } label: {
                        Circle().fill(pen.color).frame(width: 16, height: 16)
                            .padding(2)
                            .overlay(Circle().strokeBorder(Palette.ink, lineWidth: ui.pen == pen.rawValue ? 1.5 : 0))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(pen.rawValue.capitalized) pen")
                }
                Button("Done drawing") { ui.drawing = false }
                    .buttonStyle(InkButton())
                    .padding(.leading, 4)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(Palette.card.opacity(0.92), in: Capsule())
            .shadow(color: Palette.shadow.opacity(0.15), radius: 4, y: 2)
            .padding(.top, 8)
        }
    }

    private func commitStroke() {
        defer { ui.liveStroke = [] }
        guard ui.liveStroke.count > 1 else { return }
        let points = ui.liveStroke.flatMap { [Double($0.x / size.width), Double($0.y / size.height)] }
        let stroke = Stroke(color: ui.pen, width: 3, points: points)
        store.restyle(id) { $0.strokes = ($0.strokes ?? []) + [stroke] }
    }

    // MARK: move

    /// Moves the note's window by screen coordinates, since the window moves under the gesture.
    private var moveGesture: some Gesture {
        DragGesture(minimumDistance: 2, coordinateSpace: .global)
            .onChanged { _ in
                guard let window = Desk.shared.panel(id) else { return }
                let mouse = NSEvent.mouseLocation
                if ui.dragStart == nil {
                    ui.dragStart = (mouse, window.frame.origin)
                    Desk.shared.dragging = id
                }
                guard let start = ui.dragStart else { return }
                window.setFrameOrigin(CGPoint(x: start.origin.x + mouse.x - start.mouse.x,
                                              y: start.origin.y + mouse.y - start.mouse.y))
            }
            .onEnded { _ in
                ui.dragStart = nil
                Desk.shared.dragging = nil
                // Saved once on release, not on every mouse move.
                if let origin = Desk.shared.panel(id)?.frame.origin {
                    store.move(id, x: origin.x, y: origin.y)
                }
            }
    }

    // MARK: resize

    private var resizeGrip: some View {
        Canvas { ctx, size in
            for i in 0..<3 {
                let d = CGFloat(i) * 4 + 3
                var p = Path()
                p.move(to: CGPoint(x: size.width - d, y: size.height - 1))
                p.addLine(to: CGPoint(x: size.width - 1, y: size.height - d))
                ctx.stroke(p, with: .color(Palette.inkSoft.opacity(0.7)), lineWidth: 1.2)
            }
        }
        .frame(width: 14, height: 14)
        .contentShape(Rectangle())
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
        .padding(3)
        .opacity(controlsShown ? 1 : 0)
        .gesture(DragGesture(minimumDistance: 1)
            .onChanged { _ in
                // Screen coordinates, because the window resizes under the gesture.
                let mouse = NSEvent.mouseLocation
                if ui.resizeStart == nil { ui.resizeStart = (mouse, size) }
                guard let start = ui.resizeStart else { return }
                let limits = SizePreset.limits
                let w = min(max(start.size.width + mouse.x - start.mouse.x, limits.min), limits.max)
                let h = min(max(start.size.height + start.mouse.y - mouse.y, limits.min), limits.max)
                store.restyle(id) { $0.width = w.rounded(); $0.height = h.rounded() }
            }
            .onEnded { _ in ui.resizeStart = nil })
        .help("Drag to resize")
        .accessibilityLabel("Resize")
    }

    // MARK: style panel

    private var styleButton: some View {
        Button { ui.showStyle.toggle() } label: { Image(systemName: "paintpalette") }
            .buttonStyle(IconButton())
            .help("Colour, tape, stickers and drawing")
            .accessibilityLabel("Style this note")
            .popover(isPresented: $ui.showStyle, arrowEdge: .bottom) { stylePanel }
    }

    private func binding<T>(_ get: @escaping (Note) -> T, _ set: @escaping (inout Note, T) -> Void) -> Binding<T> {
        Binding(get: { get(note) }, set: { value in store.restyle(id) { set(&$0, value) } })
    }

    private var stylePanel: some View {
        VStack(alignment: .leading, spacing: 16) {
            section("Paper") {
                ColorSwatches(selection: binding({ settings.color(of: $0).rawValue }, { $0.color = $1 }))
            }
            section("Tape") {
                TapePicker(style: binding({ settings.tape(of: $0).rawValue }, { $0.tape = $1 }),
                           tint: binding({ settings.tint(of: $0).rawValue }, { $0.tapeTint = $1 }))
            }
            HStack(alignment: .top, spacing: 20) {
                section("Size") {
                    HStack(spacing: 4) {
                        ForEach(SizePreset.allCases) { preset in
                            Button(preset.label) {
                                store.restyle(id) { $0.width = preset.size.width; $0.height = preset.size.height }
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                    }
                }
                section("See-through") {
                    Slider(value: binding({ settings.opacity(of: $0) }, { $0.opacity = $1 }), in: 0.35...1)
                        .frame(width: 110)
                        .accessibilityLabel("Paper opacity")
                }
            }
            section("Stickers") {
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(32), spacing: 4), count: 8), spacing: 4) {
                    ForEach(StickerSet.all, id: \.self) { emoji in
                        Button { addSticker(emoji) } label: {
                            Text(emoji).font(.system(size: 20)).frame(width: 32, height: 32)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Add \(emoji) sticker")
                    }
                }
                Text("Drag stickers around. Right-click one to resize, tilt or remove it.")
                    .font(.system(size: 11))
                    .foregroundStyle(Palette.inkSoft)
            }
            HStack(spacing: 8) {
                Button { ui.showStyle = false; ui.drawing = true; focused = false } label: {
                    Label("Draw on it", systemImage: "pencil.tip")
                }
                .buttonStyle(InkButton())
                if !(note.strokes ?? []).isEmpty {
                    Button("Clear drawing") { store.restyle(id) { $0.strokes = nil } }
                        .buttonStyle(.bordered)
                }
                Spacer()
                Button("Reset look") {
                    store.restyle(id) {
                        $0.color = nil; $0.tape = nil; $0.tapeTint = nil; $0.opacity = nil; $0.width = nil; $0.height = nil
                    }
                }
                .buttonStyle(.borderless)
                .help("Follow the defaults in Settings again")
            }
        }
        .padding(18)
        .frame(width: 330)
        .foregroundStyle(Palette.ink)
        .preferredColorScheme(.light)
    }

    private func section<C: View>(_ title: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.system(size: 11, weight: .semibold)).textCase(.uppercase).tracking(0.5)
                .foregroundStyle(Palette.inkSoft)
            content()
        }
    }

    // MARK: due and reminder

    private var dueButton: some View {
        Button {
            ui.draftDue = note.dueAt ?? Self.nextHour()
            ui.showDue.toggle()
        } label: {
            Image(systemName: note.dueAt == nil ? "calendar.badge.plus" : "calendar")
        }
        .buttonStyle(IconButton())
        .help(note.dueAt == nil ? "Add a due time" : "Change due time")
        .accessibilityLabel(note.dueAt == nil ? "Add a due time" : "Change due time")
        .popover(isPresented: $ui.showDue, arrowEdge: .bottom) { duePopover }
    }

    private var duePopover: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 6) {
                quickDue("In 1 hour", .now.addingTimeInterval(3600))
                if let evening = at(hour: 18, daysFromNow: 0), evening > .now { quickDue("This evening", evening) }
                if let tomorrow = at(hour: 9, daysFromNow: 1) { quickDue("Tomorrow 9 am", tomorrow) }
            }
            DatePicker("Due", selection: $ui.draftDue, in: Date.now..., displayedComponents: [.date, .hourAndMinute])
                .datePickerStyle(.graphical)
                .labelsHidden()
            HStack {
                if note.dueAt != nil {
                    Button("Clear") { setDue(nil) }
                }
                Spacer()
                Button("Set due time") { setDue(ui.draftDue) }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(16)
        .frame(width: 320)
        .preferredColorScheme(.light)
    }

    private func quickDue(_ label: String, _ date: Date) -> some View {
        Button(label) { setDue(date) }
            .buttonStyle(.bordered)
            .controlSize(.small)
    }

    private func setDue(_ date: Date?) {
        store.setDue(id, dueAt: date, remindMinutes: note.remindMinutes)
        ui.showDue = false
    }

    private var remindMenu: some View {
        Menu {
            Picker("Remind me", selection: Binding(
                get: { note.remindMinutes },
                set: { minutes in
                    store.setDue(id, dueAt: note.dueAt, remindMinutes: minutes)
                    if minutes != nil { askPermission() }
                })) {
                ForEach(RemindOption.all, id: \.label) { Text($0.label).tag($0.minutes) }
            }
            .pickerStyle(.inline)
        } label: {
            Image(systemName: note.remindMinutes == nil ? "bell" : "bell.fill")
        }
        .menuStyle(.button)
        .buttonStyle(IconButton())
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Reminder: \(RemindOption.label(for: note.remindMinutes))")
        .accessibilityLabel("Reminder: \(RemindOption.label(for: note.remindMinutes))")
    }

    private func askPermission() {
        Task { @MainActor in
            if !(await Reminders.requestPermission()) {
                store.notice = "Notifications are off for Burn notes, so reminders won’t show. Turn them on in System Settings › Notifications."
            }
        }
    }

    static func nextHour() -> Date {
        Calendar.current.nextDate(after: .now, matching: DateComponents(minute: 0), matchingPolicy: .nextTime)
            ?? .now.addingTimeInterval(3600)
    }

    private func at(hour: Int, daysFromNow: Int) -> Date? {
        let cal = Calendar.current
        guard let day = cal.date(byAdding: .day, value: daysFromNow, to: .now) else { return nil }
        return cal.date(bySettingHour: hour, minute: 0, second: 0, of: day)
    }
}

extension View {
    /// Layered paper shadow. Applied after the burn mask, so the shadow follows the burning edge.
    var shadowed: some View {
        compositingGroup()
            .shadow(color: Palette.shadow.opacity(0.20), radius: 1, y: 1)
            .shadow(color: Palette.shadow.opacity(0.24), radius: 16, y: 14)
    }
}
