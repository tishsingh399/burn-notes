import SwiftUI

/// The burn. A noise field decides where the paper goes first, so the edge is ragged and organic,
/// not a clean wipe. Each frame a threshold rises through the field: below it the paper is gone,
/// just above it is char, and right at it is a glowing ember rim that throws sparks and smoke.
final class BurnSim {
    static let duration: Double = 2.6

    let field: BurnField
    private(set) var particles: [Particle] = []
    private var last: Date?
    private var rng: SplitMix

    struct Particle {
        var x, y, vx, vy: Double   // points, relative to the note's top-left
        var age = 0.0
        var life: Double
        var size: Double
        var smoke: Bool
    }

    struct Frame {
        let mask: CGImage
        let char: CGImage
        let rim: CGImage
        let particles: [Particle]
    }

    init(seed: UInt64) {
        field = BurnField(seed: seed)
        rng = SplitMix(seed &+ 1)
    }

    func frame(at date: Date, start: Date, size: CGSize) -> Frame {
        let t = min(max(date.timeIntervalSince(start) / Self.duration, 0), 1)
        let eased = 1 - pow(1 - t, 1.3)   // catches fast, then eats the rest of the page
        let threshold = Float(-0.03 + 1.18 * eased)

        let n = BurnField.size
        var mask = [UInt8](repeating: 0, count: n * n * 4)
        var char = [UInt8](repeating: 0, count: n * n * 4)
        var rim = [UInt8](repeating: 0, count: n * n * 4)
        var edge: [(Int, Int)] = []

        for y in 0..<n {
            for x in 0..<n {
                let i = y * n + x
                let p = i * 4
                let d = field.values[i] - threshold

                // Paper is kept where d > 0, with a short ramp so the edge is not jagged.
                let keep = min(max(d / 0.008, 0), 1)
                put(&mask, p, 255, 255, 255, keep)

                // Char: near-black at the edge, browning into scorched paper further out.
                if d > 0 && d < 0.12 {
                    let k = 1 - d / 0.12
                    let a = k > 0.55 ? 0.96 : pow(k / 0.55, 2.2) * 0.96
                    put(&char, p, 26 + 90 * (1 - k), 14 + 52 * (1 - k), 6 + 18 * (1 - k), a)
                }

                // Ember rim: hottest at the edge, cooling either side.
                if d > -0.02 && d < 0.008 {
                    let heat = d < 0 ? 1 + d / 0.02 : 1 - d / 0.008
                    let h = heat * heat
                    put(&rim, p, 236 + 19 * h, 92 + 128 * h, 22 + 100 * h, pow(heat, 1.2))
                    if abs(d) < 0.006 { edge.append((x, y)) }
                }
            }
        }

        step(to: date, edge: edge, scale: size.width / Double(n), burning: t < 0.95)

        return Frame(mask: Self.image(mask, n), char: Self.image(char, n), rim: Self.image(rim, n), particles: particles)
    }

    private func put(_ px: inout [UInt8], _ p: Int, _ r: Float, _ g: Float, _ b: Float, _ a: Float) {
        // Premultiplied alpha.
        let a = min(max(a, 0), 1)
        px[p] = UInt8(min(r, 255) * a)
        px[p + 1] = UInt8(min(g, 255) * a)
        px[p + 2] = UInt8(min(b, 255) * a)
        px[p + 3] = UInt8(a * 255)
    }

    private func step(to date: Date, edge: [(Int, Int)], scale: Double, burning: Bool) {
        let dt = min(date.timeIntervalSince(last ?? date), 1.0 / 20)
        last = date

        for i in particles.indices {
            particles[i].age += dt
            particles[i].x += particles[i].vx * dt
            particles[i].y += particles[i].vy * dt
            if particles[i].smoke {
                particles[i].size += 22 * dt
            } else {
                particles[i].vy -= 60 * dt                      // hot air pulls sparks up
                particles[i].vx += Double.random(in: -90...90, using: &rng) * dt  // flutter
            }
        }
        particles.removeAll { $0.age >= $0.life }

        guard burning, !edge.isEmpty else { return }
        let sparks = Int((140 * dt).rounded(.up))
        for _ in 0..<sparks {
            let (x, y) = edge[Int.random(in: 0..<edge.count, using: &rng)]
            particles.append(Particle(x: Double(x) * scale, y: Double(y) * scale,
                                      vx: .random(in: -25...25, using: &rng), vy: .random(in: -110 ... -35, using: &rng),
                                      life: .random(in: 0.45...1.1, using: &rng), size: .random(in: 1.2...2.6, using: &rng),
                                      smoke: false))
        }
        if Double.random(in: 0...1, using: &rng) < 12 * dt {
            let (x, y) = edge[Int.random(in: 0..<edge.count, using: &rng)]
            particles.append(Particle(x: Double(x) * scale, y: Double(y) * scale,
                                      vx: .random(in: -8...8, using: &rng), vy: .random(in: -45 ... -25, using: &rng),
                                      life: 1.5, size: 16, smoke: true))
        }
    }

    private static func image(_ px: [UInt8], _ n: Int) -> CGImage {
        CGImage(width: n, height: n, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: n * 4,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                provider: CGDataProvider(data: Data(px) as CFData)!,
                decode: nil, shouldInterpolate: true, intent: .defaultIntent)!
    }
}

/// Where the paper burns first: distance from an ignition point on the bottom edge,
/// roughened by three octaves of value noise. Values are 0...1, low burns first.
struct BurnField {
    static let size = 128
    let values: [Float]

    init(seed: UInt64) {
        var rng = SplitMix(seed)
        let n = Self.size
        let ignition = (x: Float.random(in: 0.15...0.85, using: &rng), y: Float(1.06))
        let octaves: [(grid: Int, weight: Float)] = [(4, 0.55), (9, 0.3), (20, 0.15)]
        let lattices = octaves.map { o in (0..<((o.grid + 1) * (o.grid + 1))).map { _ in Float.random(in: 0...1, using: &rng) } }

        var raw = [Float](repeating: 0, count: n * n)
        for y in 0..<n {
            for x in 0..<n {
                let u = Float(x) / Float(n - 1), v = Float(y) / Float(n - 1)
                var noise: Float = 0
                for (k, o) in octaves.enumerated() {
                    noise += o.weight * Self.sample(lattices[k], grid: o.grid, u, v)
                }
                let dist = hypotf(u - ignition.x, v - ignition.y) / 1.45
                raw[y * n + x] = 0.58 * dist + 0.42 * noise
            }
        }
        let lo = raw.min() ?? 0, hi = raw.max() ?? 1
        values = raw.map { ($0 - lo) / max(hi - lo, 0.0001) }
    }

    /// Smooth bilinear lookup into a (grid+1)² lattice.
    private static func sample(_ lattice: [Float], grid: Int, _ u: Float, _ v: Float) -> Float {
        let gx = u * Float(grid), gy = v * Float(grid)
        let x0 = min(Int(gx), grid - 1), y0 = min(Int(gy), grid - 1)
        let fx = gx - Float(x0), fy = gy - Float(y0)
        let sx = fx * fx * (3 - 2 * fx), sy = fy * fy * (3 - 2 * fy)
        let w = grid + 1
        let a = lattice[y0 * w + x0], b = lattice[y0 * w + x0 + 1]
        let c = lattice[(y0 + 1) * w + x0], d = lattice[(y0 + 1) * w + x0 + 1]
        return (a + (b - a) * sx) * (1 - sy) + (c + (d - c) * sx) * sy
    }
}

/// Small seeded RNG so a note's burn pattern is stable within a run.
struct SplitMix: RandomNumberGenerator {
    private var state: UInt64
    init(_ seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

/// Sparks and smoke, drawn over the note and into the window's margin.
struct Sparks: View {
    let particles: [BurnSim.Particle]
    let margin: EdgeInsets

    var body: some View {
        Canvas { ctx, _ in
            let smoke = particles.filter(\.smoke)
            let sparks = particles.filter { !$0.smoke }

            ctx.drawLayer { layer in
                layer.addFilter(.blur(radius: 9))
                for p in smoke {
                    let k = p.age / p.life
                    let alpha = (k < 0.25 ? k / 0.25 : 1 - (k - 0.25) / 0.75) * 0.32
                    layer.fill(circle(p, p.size), with: .color(Color(red: 0.36, green: 0.32, blue: 0.29).opacity(alpha)))
                }
            }
            ctx.drawLayer { layer in
                layer.blendMode = .plusLighter
                for p in sparks {
                    let k = p.age / p.life
                    let color = Color(red: 1, green: 0.86 - 0.45 * k, blue: 0.45 - 0.35 * k)
                    layer.fill(circle(p, p.size * 3), with: .color(color.opacity((1 - k) * 0.25)))  // glow
                    layer.fill(circle(p, p.size), with: .color(color.opacity(1 - k * k)))
                }
            }
        }
        .padding(EdgeInsets(top: -margin.top, leading: -margin.leading,
                            bottom: -margin.bottom, trailing: -margin.trailing))
    }

    private func circle(_ p: BurnSim.Particle, _ size: Double) -> Path {
        Path(ellipseIn: CGRect(x: p.x + margin.leading - size / 2, y: p.y + margin.top - size / 2,
                               width: size, height: size))
    }
}
