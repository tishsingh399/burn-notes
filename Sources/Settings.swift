import SwiftUI
import ServiceManagement

/// One window, three tabs: the burned gallery, how notes look and behave, and what this is.
@MainActor
final class SettingsUI: ObservableObject {
    enum Tab: String, CaseIterable, Identifiable {
        case burned, general, about
        var id: String { rawValue }
        var label: String { rawValue.capitalized }
        var icon: String {
            switch self {
            case .burned: "flame"
            case .general: "slider.horizontal.3"
            case .about: "info.circle"
            }
        }
    }

    @Published var tab: Tab = .general
    @Published var loginError: String?
    @Published var launchAtLogin = SMAppService.mainApp.status == .enabled

    func setLaunchAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            loginError = nil
        } catch {
            loginError = "macOS didn’t allow it: \(error.localizedDescription) Move Burn notes to Applications and try again."
        }
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }
}

struct SettingsView: View {
    @ObservedObject var ui: SettingsUI
    @EnvironmentObject private var store: Store

    var body: some View {
        VStack(spacing: 0) {
            tabBar
            Divider().overlay(Palette.ink.opacity(0.08))
            Group {
                switch ui.tab {
                case .burned: BurnedView()
                case .general: GeneralPane(ui: ui)
                case .about: AboutPane()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(Palette.page)
        .foregroundStyle(Palette.ink)
    }

    // Custom tab row: icon over label, the selected one sits on a soft ember tint.
    private var tabBar: some View {
        HStack(spacing: 6) {
            ForEach(SettingsUI.Tab.allCases) { tab in
                let selected = ui.tab == tab
                Button { ui.tab = tab } label: {
                    VStack(spacing: 4) {
                        Image(systemName: selected ? tab.icon + ".fill" : tab.icon)
                            .font(.system(size: 17, weight: .medium))
                            .frame(height: 20)
                        Text(tab == .burned && !store.burned.isEmpty ? "Burned (\(store.burned.count))" : tab.label)
                            .font(.system(size: 12, weight: .medium))
                            .monospacedDigit()
                    }
                    .foregroundStyle(selected ? Palette.accent : Palette.inkSoft)
                    .frame(minWidth: 84)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(selected ? Palette.accent.opacity(0.12) : .clear,
                                in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(tab.label)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(.top, 30)   // clears the traffic lights in the transparent title bar
        .padding(.bottom, 10)
        .frame(maxWidth: .infinity)
    }
}

// MARK: - General

struct GeneralPane: View {
    @ObservedObject var ui: SettingsUI
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var desk: Desk

    private var overdue: Int { store.notes.filter { ($0.dueAt ?? .distantFuture) < .now }.count }
    private var burnedThisWeek: Int {
        let week = Date.now.addingTimeInterval(-7 * 86_400)
        return store.burned.filter { $0.burnedAt > week }.count
    }

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 26) {
                    HStack(spacing: 10) {
                        stat("\(store.notes.count)", "on the desk")
                        stat("\(overdue)", "overdue", warn: overdue > 0)
                        stat("\(burnedThisWeek)", "burned in 7 days")
                    }

                    SettingsSection("New notes look like",
                                    caption: "Notes you style by hand keep their own look. “Apply to every note” resets them; stickers and drawings stay.") {
                        SettingsRow("Paper") { ColorSwatches(selection: $settings.color) }
                        SettingsRow("Tape") { TapePicker(style: $settings.tape, tint: $settings.tapeTint) }
                        SettingsRow("Size") {
                            Picker("Size", selection: $settings.sizePreset) {
                                ForEach(SizePreset.allCases) { Text($0.label).tag($0.rawValue) }
                            }
                            .pickerStyle(.segmented).labelsHidden().frame(width: 220)
                        }
                        SettingsRow("See-through") {
                            Slider(value: $settings.opacity, in: 0.35...1).frame(width: 180)
                            Text("\(Int(settings.opacity * 100))%").monospacedDigit()
                                .foregroundStyle(Palette.inkSoft).frame(width: 40, alignment: .trailing)
                        }
                        SettingsRow("") {
                            Button("Apply to every note") {
                                store.restyleAll {
                                    $0.color = nil; $0.tape = nil; $0.tapeTint = nil; $0.opacity = nil
                                    $0.width = nil; $0.height = nil
                                }
                            }
                        }
                    }

                    SettingsSection("Layout", caption: "Or drag any note wherever you like. It stays where you leave it.") {
                        SettingsRow("Arrange") {
                            Button("Grid") { desk.arrange(.grid) }
                            Button("Stack") { desk.arrange(.stack) }
                            Button("Scatter") { desk.arrange(.scatter) }
                        }
                        SettingsRow("Above windows") { Toggle("", isOn: $desk.onTop).toggleStyle(.switch).labelsHidden() }
                    }

                    SettingsSection("Shortcuts", caption: "These work from any app.") {
                        ForEach(HotKeys.list, id: \.label) { key in
                            SettingsRow(key.label) {
                                Text(key.glyphs)
                                    .font(.system(size: 13, weight: .medium, design: .rounded))
                                    .padding(.horizontal, 10).padding(.vertical, 4)
                                    .background(Color.white, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                                    .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        .strokeBorder(Palette.ink.opacity(0.14)))
                            }
                        }
                    }

                    SettingsSection("Rituals", caption: ui.loginError ?? "The notch island only shows on Macs with a notch, or floats at the top centre on others.") {
                        SettingsRow("Playful") {
                            Toggle("", isOn: $settings.playful).toggleStyle(.switch).labelsHidden()
                            Text("Notes tilt and bounce on hover").foregroundStyle(Palette.inkSoft)
                        }
                        SettingsRow("Flutter") {
                            Toggle("", isOn: $settings.flutter).toggleStyle(.switch).labelsHidden()
                            Text("Notes swing when your cursor whips past").foregroundStyle(Palette.inkSoft)
                        }
                        SettingsRow("Notch island") {
                            Toggle("", isOn: $settings.showNotch).toggleStyle(.switch).labelsHidden()
                        }
                        SettingsRow("Open at login") {
                            Toggle("", isOn: Binding(get: { ui.launchAtLogin }, set: { ui.setLaunchAtLogin($0) }))
                                .toggleStyle(.switch).labelsHidden()
                        }
                    }
                }
                .padding(28)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            preview
        }
    }

    // Live preview of the defaults.
    private var preview: some View {
        let size = (SizePreset(rawValue: settings.sizePreset) ?? .medium).size
        let scale = 190 / max(size.width, 190)
        return VStack(spacing: 18) {
            Text("Preview").font(.system(size: 11, weight: .semibold)).textCase(.uppercase).tracking(0.6)
                .foregroundStyle(Palette.inkSoft)
            ZStack(alignment: .topLeading) {
                (NoteColor(rawValue: settings.color) ?? .yellow).gradient.opacity(settings.opacity)
                Text("Buy oat milk 🥛").font(.system(size: 17, weight: .semibold))
                    .padding(EdgeInsets(top: 30, leading: 20, bottom: 0, trailing: 14))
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
            Spacer()
        }
        .padding(.top, 40)
        .frame(width: 250)
        .frame(maxHeight: .infinity)
        .background(Palette.ink.opacity(0.03))
        .accessibilityHidden(true)
    }

    private func stat(_ value: String, _ label: String, warn: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(.system(size: 24, weight: .bold, design: .rounded)).monospacedDigit()
                .foregroundStyle(warn ? Palette.accent : Palette.ink)
            Text(label).font(.system(size: 12)).foregroundStyle(Palette.inkSoft).lineLimit(1)
        }
        .padding(.horizontal, 14).padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

/// Small uppercase header, an inset panel of rows, a plain caption underneath.
struct SettingsSection<Content: View>: View {
    let title: String
    let caption: String?
    @ViewBuilder let content: Content

    init(_ title: String, caption: String? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.caption = caption
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.system(size: 11, weight: .semibold)).textCase(.uppercase).tracking(0.6)
                .foregroundStyle(Palette.inkSoft)
                .padding(.leading, 4)
            VStack(alignment: .leading, spacing: 14) { content }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Palette.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            if let caption {
                Text(caption).font(.system(size: 12)).foregroundStyle(Palette.inkSoft).padding(.leading, 4)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

struct SettingsRow<Content: View>: View {
    let label: String
    @ViewBuilder let content: Content

    init(_ label: String, @ViewBuilder content: () -> Content) {
        self.label = label
        self.content = content()
    }

    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            Text(label).frame(width: 110, alignment: .leading)
            HStack(spacing: 8) { content }
            Spacer(minLength: 0)
        }
        .font(.system(size: 13))
    }
}

// MARK: - About

struct AboutPane: View {
    private var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
    }

    var body: some View {
        VStack(spacing: 14) {
            Spacer()
            AppIconArt()
                .frame(width: 128, height: 128)
                .shadow(color: Palette.shadow.opacity(0.25), radius: 14, y: 8)
            Text("Burn notes").font(.system(size: 28, weight: .bold)).tracking(-0.4)
            Text("Version \(version)").font(.system(size: 12)).foregroundStyle(Palette.inkSoft)
            Text("Sticky notes for your desktop that burn away when you’re done.\nWrite it down, get it done, watch it go.")
                .font(.system(size: 14))
                .multilineTextAlignment(.center)
                .foregroundStyle(Palette.inkSoft)
                .padding(.top, 4)
            HStack(spacing: 14) {
                Link("Source on GitHub", destination: URL(string: "https://github.com/tishsingh399/burn-notes")!)
                Text("·").foregroundStyle(Palette.inkSoft)
                Link("Notch idea from PixelPerch", destination: URL(string: "https://github.com/Rover1218/PixelPerch")!)
            }
            .font(.system(size: 12, weight: .medium))
            .tint(Palette.accent)
            .padding(.top, 6)
            Spacer()
            Text("Made by Tina Singh").font(.system(size: 11)).foregroundStyle(Palette.inkSoft).padding(.bottom, 20)
        }
        .frame(maxWidth: .infinity)
    }
}
