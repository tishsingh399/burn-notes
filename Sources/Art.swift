import SwiftUI

/// `BurnNotes --render-art <dir>` draws the icon set, logo and README banner from the app's own views.
@MainActor
enum Art {
    static func render(to dir: URL) {
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let iconset = dir.appendingPathComponent("AppIcon.iconset")
        try? FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
        for base in [16, 32, 128, 256, 512] {
            for scale in [1, 2] {
                let name = scale == 1 ? "icon_\(base)x\(base).png" : "icon_\(base)x\(base)@2x.png"
                save(AppIconArt().frame(width: CGFloat(base), height: CGFloat(base)), scale: CGFloat(scale),
                     to: iconset.appendingPathComponent(name))
            }
        }
        save(AppIconArt().frame(width: 1024, height: 1024), scale: 1, to: dir.appendingPathComponent("icon.png"))
        save(Logo(), scale: 2, to: dir.appendingPathComponent("logo.png"))
        save(Banner(), scale: 2, to: dir.appendingPathComponent("banner.png"))
    }

    private static func save<V: View>(_ view: V, scale: CGFloat, to url: URL) {
        let renderer = ImageRenderer(content: view.environment(\.colorScheme, .light))
        renderer.scale = scale
        guard let image = renderer.cgImage else { print("could not render \(url.lastPathComponent)"); return }
        let rep = NSBitmapImageRep(cgImage: image)
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
        print("wrote \(url.path)")
    }
}

/// Icon and wordmark side by side.
struct Logo: View {
    var body: some View {
        HStack(spacing: 18) {
            AppIconArt().frame(width: 132, height: 132)
            VStack(alignment: .leading, spacing: 2) {
                Text("Burn notes").font(.system(size: 64, weight: .bold)).tracking(-1.5).foregroundStyle(Palette.ink)
                Text("Write it. Do it. Watch it burn.").font(.system(size: 22, weight: .medium))
                    .foregroundStyle(Palette.accent)
            }
        }
        .padding(24)
        .fixedSize()
    }
}

/// The README hero: dark ember backdrop, the pitch on the left, three notes on the right, one burning.
struct Banner: View {
    private let note = CGSize(width: 250, height: 250)

    var body: some View {
        ZStack {
            RadialGradient(colors: [Color(hex: 0x3d2518), Color(hex: 0x120a06)],
                           center: UnitPoint(x: 0.7, y: 0.25), startRadius: 0, endRadius: 900)
            RadialGradient(colors: [Color(hex: 0xc2561a).opacity(0.45), .clear],
                           center: UnitPoint(x: 0.78, y: 1.05), startRadius: 0, endRadius: 520)

            HStack(alignment: .center, spacing: 0) {
                VStack(alignment: .leading, spacing: 22) {
                    HStack(spacing: 14) {
                        AppIconArt().frame(width: 84, height: 84)
                        Text("Burn notes").font(.system(size: 40, weight: .bold)).tracking(-0.8)
                    }
                    Text("Sticky notes for your desktop\nthat burn away when you’re done.")
                        .font(.system(size: 46, weight: .bold)).tracking(-1.2).lineSpacing(2)
                    Text("They live on your wallpaper, peek out of your notch,\nand land in a gallery once they’ve gone up in flames.")
                        .font(.system(size: 20)).foregroundStyle(Color(hex: 0xe9dcc4).opacity(0.75)).lineSpacing(4)
                    HStack(spacing: 10) {
                        pill("Native macOS")
                        pill("Lives in your notch")
                        pill("Free and open source")
                    }
                    .padding(.top, 6)
                }
                .foregroundStyle(Color(hex: 0xfbf3e2))
                .frame(width: 760, alignment: .leading)

                ZStack {
                    sticky("Book the dentist for Thursday", color: .pink, tape: .stripes, tint: .teal,
                           stickers: ["🌸", "⭐️"])
                        .rotationEffect(.degrees(-6)).offset(x: -150, y: -60)
                    sticky("Ship the notch island", color: .mint, tape: .dots, tint: .coral, stickers: ["✨"])
                        .rotationEffect(.degrees(5)).offset(x: 160, y: -150)
                    burning("Reply to Sam about Friday").rotationEffect(.degrees(-3)).offset(x: 30, y: 190)
                }
                .frame(width: 700, height: 800)
            }
            .padding(.horizontal, 80)
        }
        .frame(width: 1600, height: 800)
        .clipped()
    }

    private func pill(_ text: String) -> some View {
        Text(text).font(.system(size: 15, weight: .semibold))
            .padding(.horizontal, 14).padding(.vertical, 8)
            .background(Color.white.opacity(0.1), in: Capsule())
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.14)))
    }

    private func paper(_ text: String, color: NoteColor, stickers: [String] = []) -> some View {
        ZStack(alignment: .topLeading) {
            color.gradient
            Text(text).font(.system(size: 20, weight: .semibold)).foregroundStyle(Palette.ink)
                .padding(EdgeInsets(top: 34, leading: 22, bottom: 0, trailing: 18))
            ForEach(Array(stickers.enumerated()), id: \.offset) { i, s in
                Text(s).font(.system(size: 40)).rotationEffect(.degrees(i == 0 ? 12 : -10))
                    .position(x: i == 0 ? note.width * 0.76 : note.width * 0.3, y: note.height * 0.72)
            }
        }
        .frame(width: note.width, height: note.height)
    }

    private func sticky(_ text: String, color: NoteColor, tape: TapeStyle, tint: TapeTint, stickers: [String]) -> some View {
        paper(text, color: color, stickers: stickers)
            .shadowed
            .overlay(alignment: .top) { TapeView(style: tape, tint: tint, width: 96, height: 24).rotationEffect(.degrees(-3)).offset(y: -10) }
    }

    /// One frame of the real burn, about two thirds of the way through.
    private func burning(_ text: String) -> some View {
        let sim = BurnSim(seed: 42)
        let start = Date(timeIntervalSinceReferenceDate: 0)
        var frame = sim.frame(at: start, start: start, size: note)
        var t = 0.0
        while t <= BurnSim.duration * 0.36 {   // step so sparks and smoke build up like the live burn
            frame = sim.frame(at: start.addingTimeInterval(t), start: start, size: note)
            t += 1.0 / 60
        }
        let margin = EdgeInsets(top: 80, leading: 40, bottom: 40, trailing: 40)
        return paper(text, color: .yellow)
            .overlay(Image(decorative: frame.char, scale: 1).resizable().interpolation(.high))
            .mask(Image(decorative: frame.mask, scale: 1).resizable().interpolation(.high))
            .shadowed
            .overlay(Image(decorative: frame.rim, scale: 1).resizable().interpolation(.high))
            .overlay(Image(decorative: frame.rim, scale: 1).resizable().interpolation(.high)
                .blur(radius: 5).opacity(0.8).blendMode(.plusLighter))
            .overlay { Sparks(particles: frame.particles, margin: margin) }
    }
}
