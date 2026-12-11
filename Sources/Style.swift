import SwiftUI

extension String {
    /// Same value every launch (Swift's hashValue changes per run), for tilts and burn patterns.
    var stableHash: Int { unicodeScalars.reduce(5381) { ($0 &* 33) &+ Int($1.value) } & .max }
}

// MARK: - Paper

enum NoteColor: String, CaseIterable, Identifiable {
    case yellow, pink, peach, mint, sky, lavender, white, kraft
    var id: String { rawValue }

    var top: Color {
        switch self {
        case .yellow: Color(hex: 0xfbf0c6)
        case .pink: Color(hex: 0xfde4ea)
        case .peach: Color(hex: 0xfdeadb)
        case .mint: Color(hex: 0xe2f5e7)
        case .sky: Color(hex: 0xe1effb)
        case .lavender: Color(hex: 0xece6fb)
        case .white: Color(hex: 0xfffdf8)
        case .kraft: Color(hex: 0xe8d6b6)
        }
    }

    var bottom: Color {
        switch self {
        case .yellow: Color(hex: 0xf6e3a3)
        case .pink: Color(hex: 0xf8c9d5)
        case .peach: Color(hex: 0xf9d1b5)
        case .mint: Color(hex: 0xc5eacf)
        case .sky: Color(hex: 0xc3ddf4)
        case .lavender: Color(hex: 0xd8ccf5)
        case .white: Color(hex: 0xf3efe6)
        case .kraft: Color(hex: 0xd6bf97)
        }
    }

    var label: String { rawValue.capitalized }
    var gradient: LinearGradient { LinearGradient(colors: [top, bottom], startPoint: .top, endPoint: .bottom) }
}

enum SizePreset: String, CaseIterable, Identifiable {
    case small, medium, large
    var id: String { rawValue }
    var size: CGSize {
        switch self {
        case .small: CGSize(width: 180, height: 180)
        case .medium: CGSize(width: 240, height: 240)
        case .large: CGSize(width: 300, height: 300)
        }
    }
    var label: String { rawValue.capitalized }
    static let limits = (min: CGFloat(150), max: CGFloat(480))
}

// MARK: - Tape

enum TapeStyle: String, CaseIterable, Identifiable {
    case none, clear, stripes, dots, grid, plain
    var id: String { rawValue }
    var label: String {
        switch self {
        case .none: "None"
        case .clear: "Clear"
        case .stripes: "Washi stripes"
        case .dots: "Washi dots"
        case .grid: "Washi grid"
        case .plain: "Washi plain"
        }
    }
    var isWashi: Bool { ![.none, .clear].contains(self) }
}

enum TapeTint: String, CaseIterable, Identifiable {
    case coral, mustard, sage, teal, lilac, ink
    var id: String { rawValue }
    var color: Color {
        switch self {
        case .coral: Color(hex: 0xe8795f)
        case .mustard: Color(hex: 0xd9a63a)
        case .sage: Color(hex: 0x8fae8b)
        case .teal: Color(hex: 0x4d9a9a)
        case .lilac: Color(hex: 0xa98fd6)
        case .ink: Color(hex: 0x3a3330)
        }
    }
}

/// A strip of tape across the top of a note. Washi gets torn, zig-zag ends and a printed pattern.
struct TapeView: View {
    let style: TapeStyle
    let tint: TapeTint
    var width: CGFloat = 84
    var height: CGFloat = 22

    var body: some View {
        switch style {
        case .none:
            EmptyView()
        case .clear:
            Rectangle()
                .fill(Color.white.opacity(0.5))
                .frame(width: width, height: height - 2)
                .shadow(color: Palette.shadow.opacity(0.08), radius: 0.5, y: 0.5)
        default:
            Canvas { ctx, size in
                let strip = Self.torn(size)
                ctx.clip(to: strip)
                ctx.fill(strip, with: .color(tint.color.opacity(0.82)))
                let ink = GraphicsContext.Shading.color(.white.opacity(0.42))
                switch style {
                case .stripes:
                    var x: CGFloat = -size.height
                    while x < size.width {
                        var p = Path()
                        p.move(to: CGPoint(x: x, y: size.height))
                        p.addLine(to: CGPoint(x: x + size.height, y: 0))
                        ctx.stroke(p, with: ink, lineWidth: 3.5)
                        x += 9
                    }
                case .dots:
                    for row in 0..<3 {
                        var x: CGFloat = row % 2 == 0 ? 4 : 9
                        while x < size.width {
                            ctx.fill(Path(ellipseIn: CGRect(x: x, y: 3 + CGFloat(row) * 6.5, width: 3.2, height: 3.2)), with: ink)
                            x += 10
                        }
                    }
                case .grid:
                    for x in stride(from: CGFloat(3), to: size.width, by: 7) {
                        ctx.stroke(Path { $0.move(to: CGPoint(x: x, y: 0)); $0.addLine(to: CGPoint(x: x, y: size.height)) }, with: ink, lineWidth: 1)
                    }
                    for y in stride(from: CGFloat(3), to: size.height, by: 7) {
                        ctx.stroke(Path { $0.move(to: CGPoint(x: 0, y: y)); $0.addLine(to: CGPoint(x: size.width, y: y)) }, with: ink, lineWidth: 1)
                    }
                default:
                    break
                }
            }
            .frame(width: width, height: height)
            .shadow(color: Palette.shadow.opacity(0.12), radius: 0.8, y: 0.8)
        }
    }

    /// A rectangle whose short ends are torn into small zig-zags.
    static func torn(_ size: CGSize) -> Path {
        var p = Path()
        let teeth = 5
        let step = size.height / CGFloat(teeth)
        p.move(to: CGPoint(x: 3, y: 0))
        p.addLine(to: CGPoint(x: size.width - 3, y: 0))
        for i in 0..<teeth {
            p.addLine(to: CGPoint(x: size.width - (i % 2 == 0 ? 0 : 3), y: CGFloat(i) * step + step / 2))
        }
        p.addLine(to: CGPoint(x: size.width - 3, y: size.height))
        p.addLine(to: CGPoint(x: 3, y: size.height))
        for i in 0..<teeth {
            p.addLine(to: CGPoint(x: i % 2 == 0 ? 0 : 3, y: size.height - CGFloat(i) * step - step / 2))
        }
        p.closeSubpath()
        return p
    }
}

// MARK: - Stickers and pens

enum StickerSet {
    static let all = ["🔥", "⭐️", "✨", "💖", "🌸", "🌼", "🍓", "🍋", "🌈", "☕️", "🍀", "🐱",
                      "🐸", "🎀", "📌", "✅", "❗️", "💡", "🎉", "😊", "😴", "🌙", "☀️", "👀"]
}

enum PenColor: String, CaseIterable, Identifiable {
    case ink, red, blue, green, orange
    var id: String { rawValue }
    var color: Color {
        switch self {
        case .ink: Palette.ink
        case .red: Color(hex: 0xc0392b)
        case .blue: Color(hex: 0x2a5db0)
        case .green: Color(hex: 0x2e7d4f)
        case .orange: Color(hex: 0xd2691e)
        }
    }
}

/// Drawings on a note, stored as fractions of its size.
struct StrokesView: View {
    let strokes: [Stroke]
    var live: [CGPoint] = []
    var liveColor: String = "ink"

    var body: some View {
        Canvas { ctx, size in
            let style = StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round)
            for stroke in strokes {
                var path = Path()
                for i in stride(from: 0, to: stroke.points.count - 1, by: 2) {
                    let pt = CGPoint(x: stroke.points[i] * size.width, y: stroke.points[i + 1] * size.height)
                    i == 0 ? path.move(to: pt) : path.addLine(to: pt)
                }
                ctx.stroke(path, with: .color((PenColor(rawValue: stroke.color) ?? .ink).color),
                           style: StrokeStyle(lineWidth: stroke.width, lineCap: .round, lineJoin: .round))
            }
            if live.count > 1 {
                var path = Path()
                path.addLines(live)
                ctx.stroke(path, with: .color((PenColor(rawValue: liveColor) ?? .ink).color), style: style)
            }
        }
        .allowsHitTesting(false)
    }
}

// MARK: - Settings

@MainActor
final class AppSettings: ObservableObject {
    static let shared = AppSettings()
    private let defaults = UserDefaults.standard

    @Published var color: String { didSet { defaults.set(color, forKey: "color") } }
    @Published var tape: String { didSet { defaults.set(tape, forKey: "tape") } }
    @Published var tapeTint: String { didSet { defaults.set(tapeTint, forKey: "tapeTint") } }
    @Published var sizePreset: String { didSet { defaults.set(sizePreset, forKey: "sizePreset") } }
    @Published var opacity: Double { didSet { defaults.set(opacity, forKey: "opacity") } }
    @Published var playful: Bool { didSet { defaults.set(playful, forKey: "playful") } }
    @Published var flutter: Bool { didSet { defaults.set(flutter, forKey: "flutter") } }
    @Published var showNotch: Bool { didSet { defaults.set(showNotch, forKey: "showNotch") } }

    init() {
        color = defaults.string(forKey: "color") ?? NoteColor.yellow.rawValue
        tape = defaults.string(forKey: "tape") ?? TapeStyle.clear.rawValue
        tapeTint = defaults.string(forKey: "tapeTint") ?? TapeTint.coral.rawValue
        sizePreset = defaults.string(forKey: "sizePreset") ?? SizePreset.medium.rawValue
        opacity = defaults.object(forKey: "opacity") as? Double ?? 1
        playful = defaults.object(forKey: "playful") as? Bool ?? true
        flutter = defaults.object(forKey: "flutter") as? Bool ?? true
        showNotch = defaults.object(forKey: "showNotch") as? Bool ?? true
    }

    // A note's own choice wins; otherwise it follows these defaults.
    func size(of note: Note) -> CGSize {
        if let w = note.width, let h = note.height { return CGSize(width: w, height: h) }
        return (SizePreset(rawValue: sizePreset) ?? .medium).size
    }
    func color(of note: Note) -> NoteColor { NoteColor(rawValue: note.color ?? color) ?? .yellow }
    func tape(of note: Note) -> TapeStyle { TapeStyle(rawValue: note.tape ?? tape) ?? .clear }
    func tint(of note: Note) -> TapeTint { TapeTint(rawValue: note.tapeTint ?? tapeTint) ?? .coral }
    func opacity(of note: Note) -> Double { note.opacity ?? opacity }
}

// MARK: - Pickers shared by the note panel and Settings

struct ColorSwatches: View {
    @Binding var selection: String

    var body: some View {
        HStack(spacing: 8) {
            ForEach(NoteColor.allCases) { c in
                Button { selection = c.rawValue } label: {
                    Circle()
                        .fill(c.gradient)
                        .frame(width: 24, height: 24)
                        .overlay(Circle().strokeBorder(Palette.ink.opacity(0.15)))
                        .padding(3)
                        .overlay(Circle().strokeBorder(Palette.ink, lineWidth: selection == c.rawValue ? 2 : 0))
                }
                .buttonStyle(.plain)
                .help(c.label)
                .accessibilityLabel("\(c.label) paper")
                .accessibilityAddTraits(selection == c.rawValue ? .isSelected : [])
            }
        }
    }
}

struct TapePicker: View {
    @Binding var style: String
    @Binding var tint: String

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                ForEach(TapeStyle.allCases) { t in
                    Button { style = t.rawValue } label: {
                        ZStack {
                            RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color(hex: 0xf6e3a3))
                            if t == .none {
                                Image(systemName: "nosign").font(.system(size: 12)).foregroundStyle(Palette.inkSoft)
                            } else {
                                TapeView(style: t, tint: TapeTint(rawValue: tint) ?? .coral, width: 34, height: 12)
                            }
                        }
                        .frame(width: 44, height: 30)
                        .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .strokeBorder(Palette.ink, lineWidth: style == t.rawValue ? 2 : 0))
                    }
                    .buttonStyle(.plain)
                    .help(t.label)
                    .accessibilityLabel("\(t.label) tape")
                    .accessibilityAddTraits(style == t.rawValue ? .isSelected : [])
                }
            }
            if TapeStyle(rawValue: style)?.isWashi == true {
                HStack(spacing: 8) {
                    ForEach(TapeTint.allCases) { t in
                        Button { tint = t.rawValue } label: {
                            Circle().fill(t.color).frame(width: 18, height: 18)
                                .padding(2)
                                .overlay(Circle().strokeBorder(Palette.ink, lineWidth: tint == t.rawValue ? 2 : 0))
                        }
                        .buttonStyle(.plain)
                        .help(t.rawValue.capitalized)
                        .accessibilityLabel("\(t.rawValue.capitalized) washi")
                    }
                }
            }
        }
    }
}
