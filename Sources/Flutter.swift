import SwiftUI

/// One note's swing: an angle in degrees around its tape, sprung back to rest.
@MainActor
final class FlutterState: ObservableObject {
    @Published private(set) var angle: Double = 0
    private var velocity: Double = 0   // degrees per second

    var resting: Bool { abs(angle) < 0.02 && abs(velocity) < 0.05 }

    func push(_ impulse: Double) { velocity += impulse }

    /// Damped spring, about 2 swings a second, settling in roughly two seconds.
    func step(_ dt: Double) {
        let stiffness = 190.0, damping = 3.3
        velocity += (-stiffness * angle - damping * velocity) * dt
        let next = min(max(angle + velocity * dt, -10), 10)
        if resting && abs(next) < 0.02 { if angle != 0 { angle = 0 }; velocity = 0; return }
        angle = next
    }

    /// Strength of a cursor passing `distance` points outside the paper, moving `vx` points per tick.
    /// Same shape as LuckyDangle's charm nudge: a 40pt reach, squared falloff, speed clamped to ±14.
    static func impulse(distance: Double, vx: Double, lever: Double) -> Double {
        guard distance > 0, distance < 40 else { return 0 }
        let falloff = (40 - distance) / 40
        // Pushing the lower part of a note rightwards swings its bottom right: anticlockwise, so negative.
        return -min(max(vx, -14), 14) * falloff * falloff * lever * 9
    }
}

/// Polls the cursor (notes can't see it outside their own windows) and flutters the notes it whips past.
@MainActor
final class Flutterer {
    private var states: [String: FlutterState] = [:]
    private var timer: Timer?
    private var last = NSEvent.mouseLocation

    func state(_ id: String) -> FlutterState {
        if let s = states[id] { return s }
        let s = FlutterState()
        states[id] = s
        return s
    }

    func forget(_ id: String) { states[id] = nil }

    func start(papers: @escaping () -> [(id: String, rect: CGRect)], enabled: @escaping () -> Bool) {
        timer = Timer.scheduledTimer(withTimeInterval: 1.0 / 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick(papers: papers(), enabled: enabled()) }
        }
    }

    private func tick(papers: [(id: String, rect: CGRect)], enabled: Bool) {
        let mouse = NSEvent.mouseLocation
        let vx = mouse.x - last.x
        last = mouse
        guard enabled, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }

        if abs(vx) > 1 {
            for paper in papers {
                let dx = max(paper.rect.minX - mouse.x, 0, mouse.x - paper.rect.maxX)
                let dy = max(paper.rect.minY - mouse.y, 0, mouse.y - paper.rect.maxY)
                let lever = min(max((paper.rect.maxY - mouse.y) / paper.rect.height, 0.2), 1)   // pinned at the top
                let kick = FlutterState.impulse(distance: (dx * dx + dy * dy).squareRoot(), vx: vx, lever: lever)
                if kick != 0 { state(paper.id).push(kick) }
            }
        }
        for s in states.values where !s.resting {
            s.step(1.0 / 120)   // two fixed half-steps per tick keep the spring stable
            s.step(1.0 / 120)
        }
    }
}
