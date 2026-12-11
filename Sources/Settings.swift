import SwiftUI

/// Settings and dashboard in one window: what's on the desk, and how new notes look.
struct SettingsView: View {
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var desk: Desk

    private var burnedThisWeek: Int {
        let week = Date.now.addingTimeInterval(-7 * 86400)
        return store.burned.filter { $0.burnedAt > week }.count
    }
    private var overdue: Int { store.notes.filter { ($0.dueAt ?? .distantFuture) < .now }.count }

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Burn notes").font(.system(size: 28, weight: .bold))
                        Text("How your stickies look and where they sit.")
                            .foregroundStyle(Palette.inkSoft)
                    }

                    // Dashboard numbers.
                    HStack(spacing: 12) {
                        stat("\(store.notes.count)", "on the desk")
                        stat("\(overdue)", "overdue", warn: overdue > 0)
                        stat("\(burnedThisWeek)", "this week")
                        stat("\(store.burned.count)", "in the archive")
                    }

                    group("New notes look like") {
                        row("Paper") { ColorSwatches(selection: $settings.color) }
                        row("Tape") { TapePicker(style: $settings.tape, tint: $settings.tapeTint) }
                        row("Size") {
                            Picker("Size", selection: $settings.sizePreset) {
                                ForEach(SizePreset.allCases) { Text($0.label).tag($0.rawValue) }
                            }
                            .pickerStyle(.segmented)
                            .labelsHidden()
                            .frame(width: 240)
                        }
                        row("See-through") {
                            HStack {
                                Slider(value: $settings.opacity, in: 0.35...1).frame(width: 200)
                                Text("\(Int(settings.opacity * 100))%").monospacedDigit()
                                    .foregroundStyle(Palette.inkSoft).frame(width: 40, alignment: .trailing)
                            }
                        }
                        HStack {
                            Spacer()
                            Button("Apply to every note") {
                                store.restyleAll {
                                    $0.color = nil; $0.tape = nil; $0.tapeTint = nil; $0.opacity = nil
                                    $0.width = nil; $0.height = nil
                                }
                            }
                            .help("Notes you styled by hand go back to these defaults. Stickers and drawings stay.")
                        }
                    }

                    group("Layout") {
                        HStack(spacing: 10) {
                            layoutButton("Grid", "square.grid.2x2") { desk.arrange(.grid) }
                            layoutButton("Stack", "square.stack") { desk.arrange(.stack) }
                            layoutButton("Scatter", "sparkles") { desk.arrange(.scatter) }
                        }
                        Toggle("Keep notes above other windows", isOn: $desk.onTop)
                    }

                    group("Fun") {
                        Toggle("Playful: notes tilt and bounce when you hover", isOn: $settings.playful)
                        Toggle("Notch island: ember, count and quick notes in the notch", isOn: $settings.showNotch)
                    }

                    HStack(spacing: 10) {
                        Button { desk.newNote() } label: { Label("New note", systemImage: "plus") }
                            .buttonStyle(InkButton())
                        Button("Open burned notes") { desk.showBurned() }
                    }
                }
                .padding(32)
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            // Live preview of the defaults.
            VStack(spacing: 14) {
                Text("Preview").font(.system(size: 11, weight: .semibold)).textCase(.uppercase).tracking(0.5)
                    .foregroundStyle(Palette.inkSoft)
                preview
                Spacer()
            }
            .padding(.top, 60)
            .frame(width: 280)
            .frame(maxHeight: .infinity)
            .background(Palette.page)
        }
        .foregroundStyle(Palette.ink)
        .background(Palette.card)
    }

    private var preview: some View {
        let size = (SizePreset(rawValue: settings.sizePreset) ?? .medium).size
        let scale = 200 / max(size.width, 200)
        return ZStack(alignment: .topLeading) {
            (NoteColor(rawValue: settings.color) ?? .yellow).gradient.opacity(settings.opacity)
            Text("Buy oat milk 🥛").font(.system(size: 17, weight: .semibold)).padding(EdgeInsets(top: 30, leading: 20, bottom: 0, trailing: 14))
        }
        .frame(width: size.width, height: size.height)
        .overlay(alignment: .top) {
            TapeView(style: TapeStyle(rawValue: settings.tape) ?? .clear, tint: TapeTint(rawValue: settings.tapeTint) ?? .coral)
                .rotationEffect(.degrees(-2)).offset(y: -9)
        }
        .shadowed
        .rotationEffect(.degrees(settings.playful ? -2 : 0))
        .scaleEffect(scale)
        .frame(width: size.width * scale, height: size.height * scale)
        .animation(.spring(duration: 0.35, bounce: 0.3), value: settings.sizePreset)
        .accessibilityHidden(true)
    }

    private func stat(_ value: String, _ label: String, warn: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(.system(size: 26, weight: .bold, design: .rounded)).monospacedDigit()
                .foregroundStyle(warn ? Palette.accent : Palette.ink)
            Text(label).font(.system(size: 12)).foregroundStyle(Palette.inkSoft)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.page, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    private func group<C: View>(_ title: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(title).font(.system(size: 15, weight: .semibold))
            content()
        }
    }

    private func row<C: View>(_ label: String, @ViewBuilder _ content: () -> C) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 16) {
            Text(label).foregroundStyle(Palette.inkSoft).frame(width: 90, alignment: .leading)
            content()
        }
    }

    private func layoutButton(_ title: String, _ icon: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: icon).font(.system(size: 18))
                Text(title).font(.system(size: 12, weight: .medium))
            }
            .frame(width: 84, height: 64)
            .background(Palette.page, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Arrange notes: \(title)")
    }
}
