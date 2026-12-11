import SwiftUI
import Carbon

/// The app icon, drawn in code so the About tab and the .icns come from one drawing:
/// a sticky note with coral washi tape, its corner burning away on a dark ember tile.
struct AppIconArt: View {
    var body: some View {
        Canvas { ctx, size in
            let s = min(size.width, size.height)
            // macOS icon grid: the tile sits inside a ~10% margin.
            let tile = Path(roundedRect: CGRect(x: s * 0.098, y: s * 0.098, width: s * 0.804, height: s * 0.804),
                            cornerRadius: s * 0.18, style: .continuous)
            ctx.drawLayer { tileCtx in
                tileCtx.addFilter(.shadow(color: .black.opacity(0.35), radius: s * 0.02, y: s * 0.012))
                tileCtx.fill(tile, with: .radialGradient(Gradient(colors: [Color(hex: 0x3d2518), Color(hex: 0x150c07)]),
                                                         center: CGPoint(x: s * 0.5, y: s * 0.28),
                                                         startRadius: 0, endRadius: s * 0.72))
            }
            ctx.drawLayer { glow in
                glow.clip(to: tile)
                glow.fill(tile,
                          with: .radialGradient(Gradient(colors: [Color(hex: 0xc2561a).opacity(0.55), .clear]),
                                                center: CGPoint(x: s * 0.6, y: s * 0.9), startRadius: 0, endRadius: s * 0.45))
            }

            // The note, tilted, in its own coordinate space centred on the tile.
            let w = s * 0.46
            let paper = CGRect(x: -w / 2, y: -w / 2, width: w, height: w)
            let burn = Self.burnEdge(center: CGPoint(x: w * 0.5, y: w * 0.5), radius: w * 0.4)

            ctx.drawLayer { note in
                note.translateBy(x: s * 0.5, y: s * 0.49)
                note.rotate(by: .degrees(-7))

                // Shadow from the paper's outline only, so the writing doesn't cast one.
                note.drawLayer { shade in
                    shade.addFilter(.shadow(color: .black.opacity(0.55), radius: s * 0.025, y: s * 0.018))
                    shade.clip(to: burn, options: .inverse)
                    shade.fill(Path(paper), with: .color(Color(hex: 0xf3dc98)))
                }
                note.drawLayer { body in
                    body.clip(to: Path(paper))
                    body.clip(to: burn, options: .inverse)
                    body.fill(Path(paper), with: .linearGradient(Gradient(colors: [Color(hex: 0xfdf3cf), Color(hex: 0xf3dc98)]),
                                                                 startPoint: CGPoint(x: 0, y: -w / 2), endPoint: CGPoint(x: 0, y: w / 2)))
                    // Scorch creeping in from the burning edge.
                    body.stroke(burn, with: .color(Color(hex: 0x8a5a2a).opacity(0.4)), lineWidth: w * 0.22)
                    body.stroke(burn, with: .color(Color(hex: 0x4a2a14)), lineWidth: w * 0.13)
                    body.stroke(burn, with: .color(Color(hex: 0x1e120a)), lineWidth: w * 0.08)
                    // Handwriting.
                    for (i, len) in [0.64, 0.52, 0.3].enumerated() {
                        let line = CGRect(x: -w * 0.34, y: -w * 0.16 + CGFloat(i) * w * 0.12, width: w * len, height: w * 0.038)
                        body.fill(Path(roundedRect: line, cornerRadius: w * 0.019), with: .color(Color(hex: 0x2a2118).opacity(0.78)))
                    }
                }

                // Glowing rim along the burning edge, spilling into the gap.
                note.drawLayer { rim in
                    rim.clip(to: Path(paper.insetBy(dx: -w * 0.04, dy: -w * 0.04)))
                    rim.addFilter(.blur(radius: w * 0.035))
                    rim.stroke(burn, with: .color(Color(hex: 0xf0a03a)), lineWidth: w * 0.07)
                }
                note.drawLayer { rim in
                    rim.clip(to: Path(paper))
                    rim.stroke(burn, with: .linearGradient(Gradient(colors: [Color(hex: 0xfbe08a), Color(hex: 0xf0a03a), Color(hex: 0xc2561a)]),
                                                           startPoint: CGPoint(x: 0, y: 0), endPoint: CGPoint(x: w / 2, y: w / 2)),
                               lineWidth: w * 0.024)
                }

                // Washi tape: coral with white stripes, torn ends.
                note.drawLayer { tape in
                    tape.translateBy(x: 0, y: -w / 2)
                    tape.rotate(by: .degrees(4))
                    let size = CGSize(width: w * 0.46, height: w * 0.13)
                    tape.translateBy(x: -size.width / 2, y: -size.height / 2)
                    let strip = TapeView.torn(size)
                    tape.clip(to: strip)
                    tape.fill(strip, with: .color(Color(hex: 0xe8795f).opacity(0.92)))
                    var x = -size.height
                    while x < size.width {
                        var p = Path()
                        p.move(to: CGPoint(x: x, y: size.height))
                        p.addLine(to: CGPoint(x: x + size.height, y: 0))
                        tape.stroke(p, with: .color(.white.opacity(0.45)), lineWidth: w * 0.022)
                        x += w * 0.06
                    }
                }

                // A few sparks lifting off the corner.
                note.drawLayer { sparks in
                    sparks.addFilter(.blur(radius: w * 0.006))
                    for (dx, dy, r) in [(0.30, 0.08, 0.022), (0.44, 0.0, 0.016), (0.16, 0.2, 0.014), (0.52, 0.16, 0.012), (0.38, -0.08, 0.01)] {
                        let c = CGPoint(x: w * dx, y: w * dy)
                        sparks.fill(Path(ellipseIn: CGRect(x: c.x - w * r, y: c.y - w * r, width: w * r * 2, height: w * r * 2)),
                                    with: .color(Color(hex: dx > 0.4 ? 0xfbe08a : 0xf0a03a)))
                    }
                }
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityLabel("Burn notes icon")
    }

    /// A ragged circle around the burning corner.
    static func burnEdge(center: CGPoint, radius: CGFloat) -> Path {
        var p = Path()
        let steps = 120
        for i in 0...steps {
            let t = Double(i) / Double(steps) * 2 * .pi
            let r = radius * (1 + 0.09 * sin(5 * t + 0.6) + 0.05 * sin(11 * t) + 0.025 * sin(23 * t + 1.3))
            let pt = CGPoint(x: center.x + r * cos(t), y: center.y + r * sin(t))
            i == 0 ? p.move(to: pt) : p.addLine(to: pt)
        }
        p.closeSubpath()
        return p
    }
}

/// Global shortcuts that work from any app, with no accessibility permission (Carbon hot keys).
enum HotKeys {
    struct Key { let label: String; let glyphs: String; let code: UInt32; let action: @MainActor () -> Void }

    @MainActor static let list: [Key] = [
        Key(label: "New note", glyphs: "⌃⌥N", code: UInt32(kVK_ANSI_N)) { Desk.shared.newNote() },
        Key(label: "Show notes", glyphs: "⌃⌥S", code: UInt32(kVK_ANSI_S)) { Desk.shared.showNotes() },
        Key(label: "Burned notes", glyphs: "⌃⌥B", code: UInt32(kVK_ANSI_B)) { Desk.shared.showBurned() },
    ]

    @MainActor static func register() {
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var id = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                              nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
            let index = Int(id.id)
            DispatchQueue.main.async { MainActor.assumeIsolated { HotKeys.list[safe: index]?.action() } }
            return noErr
        }, 1, &spec, nil, nil)

        for (i, key) in list.enumerated() {
            var ref: EventHotKeyRef?
            let id = EventHotKeyID(signature: OSType(0x424E_4F54), id: UInt32(i))   // 'BNOT'
            // shortcut: a combo another app already owns just fails silently; add a recorder if that bites.
            RegisterEventHotKey(key.code, UInt32(controlKey | optionKey), id, GetApplicationEventTarget(), 0, &ref)
        }
    }
}

extension Array {
    subscript(safe index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}
