import SwiftUI

/// @State is a macro the Command Line Tools can't expand, so the gallery's state lives here.
final class ArchiveUI: ObservableObject {
    @Published var query = ""
    @Published var pendingDelete: BurnedNote?
    @Published var confirmEmpty = false
}

/// Every note you've burned, newest first, grouped by day. Restore puts one back on the desktop.
struct BurnedView: View {
    @EnvironmentObject private var store: Store
    @StateObject private var ui = ArchiveUI()

    private var filtered: [BurnedNote] {
        let q = ui.query.trimmingCharacters(in: .whitespaces)
        return q.isEmpty ? store.burned : store.burned.filter { $0.note.title.localizedCaseInsensitiveContains(q) }
    }

    private var sections: [(title: String, items: [BurnedNote])] {
        let cal = Calendar.current
        var result: [(String, [BurnedNote])] = []
        for item in filtered {
            let title = cal.isDateInToday(item.burnedAt) ? "Today"
                : cal.isDateInYesterday(item.burnedAt) ? "Yesterday"
                : item.burnedAt.formatted(.dateTime.weekday(.wide).day().month(.wide))
            if result.last?.0 == title { result[result.count - 1].1.append(item) } else { result.append((title, [item])) }
        }
        return result
    }

    private var summary: String {
        let total = store.burned.count
        let week = store.burned.filter { $0.burnedAt > Date().addingTimeInterval(-7 * 86_400) }.count
        return "\(total) \(total == 1 ? "note" : "notes") burned · \(week) this week"
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                header.padding(.bottom, 32)
                if store.burned.isEmpty {
                    message(icon: "flame", title: "Nothing burned yet",
                            body: "Notes you burn land here, so you can always find them or put them back.")
                } else if filtered.isEmpty {
                    message(icon: "magnifyingglass", title: "No burned notes match “\(ui.query)”", body: "Try another word.")
                } else {
                    ForEach(sections, id: \.title) { section in
                        VStack(alignment: .leading, spacing: 14) {
                            Text(section.title)
                                .font(.system(size: 12, weight: .semibold))
                                .tracking(0.6)
                                .textCase(.uppercase)
                                .foregroundStyle(Palette.inkSoft)
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 180, maximum: 240), spacing: 20, alignment: .top)],
                                      alignment: .leading, spacing: 20) {
                                ForEach(section.items) { item in
                                    BurnedCard(item: item,
                                               onRestore: { store.restore(item.id) },
                                               onDelete: { ui.pendingDelete = item })
                                }
                            }
                        }
                        .padding(.bottom, 36)
                    }
                }
            }
            .padding(.horizontal, 36)
            .padding(.top, 28)
            .padding(.bottom, 40)
        }
        .foregroundStyle(Palette.ink)
        .confirmationDialog("Delete this note forever?",
                            isPresented: Binding(get: { ui.pendingDelete != nil }, set: { if !$0 { ui.pendingDelete = nil } }),
                            presenting: ui.pendingDelete) { item in
            Button("Delete forever", role: .destructive) { store.deleteForever(item.id) }
            Button("Cancel", role: .cancel) {}
        } message: { item in
            Text("“\(item.note.title)” will be gone for good. This can’t be undone.")
        }
        .confirmationDialog("Empty the archive?", isPresented: $ui.confirmEmpty) {
            Button("Delete all \(store.burned.count) forever", role: .destructive) { store.emptyArchive() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Every burned note will be gone for good. This can’t be undone.")
        }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Burned").font(.system(size: 26, weight: .bold)).tracking(-0.3)
                Text(summary).font(.system(size: 13)).monospacedDigit().foregroundStyle(Palette.inkSoft)
            }
            Spacer()
            if !store.burned.isEmpty {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass").foregroundStyle(Palette.inkSoft)
                    TextField("Search burned notes", text: $ui.query)
                        .textFieldStyle(.plain)
                }
                .font(.system(size: 13))
                .padding(.horizontal, 10)
                .frame(width: 220, height: 32)
                .background(Color.white, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Color(hex: 0xb9a98c)))

                Button("Empty archive…") { ui.confirmEmpty = true }
                    .buttonStyle(.borderless)
                    .foregroundStyle(Palette.accent)
                    .font(.system(size: 13, weight: .medium))
            }
        }
    }

    private func message(icon: String, title: String, body: String) -> some View {
        VStack(spacing: 8) {
            Image(systemName: icon).font(.system(size: 26)).foregroundStyle(Color(hex: 0xc2561a)).padding(.bottom, 4)
            Text(title).font(.system(size: 15, weight: .semibold))
            Text(body).font(.system(size: 13)).foregroundStyle(Palette.inkSoft).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 80)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(Palette.ink.opacity(0.14), style: StrokeStyle(lineWidth: 1.5, dash: [6, 6]))
        )
    }
}

/// A burned note: the same paper, scorched at the corner where the fire started.
struct BurnedCard: View {
    let item: BurnedNote
    let onRestore: () -> Void
    let onDelete: () -> Void
    @StateObject private var hover = Hover()

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                if Date.now.timeIntervalSince(item.burnedAt) < 86_400 {
                    Text("Fresh")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Palette.accent)
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .background(Color(hex: 0xf0a03a).opacity(0.22), in: Capsule())
                        .accessibilityLabel("Burned in the last day")
                }
                Spacer(minLength: 0)
                Label(item.burnedAt.formatted(date: .omitted, time: .shortened), systemImage: "flame.fill")
                    .font(.system(size: 12))
                    .labelStyle(TightLabel())
                    .foregroundStyle(Palette.inkSoft)
            }
            .padding(.trailing, 8)
            Text(item.note.title)
                .font(.system(size: 15, weight: .semibold))
                .lineSpacing(2)
                .lineLimit(6)
                .frame(maxWidth: .infinity, alignment: .leading)

            Spacer(minLength: 0)

            HStack(spacing: 2) {
                Button(action: onRestore) { Label("Bring it back", systemImage: "arrow.uturn.backward") }
                    .buttonStyle(.plain)
                    .labelStyle(TightLabel())
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Palette.ink)
                    .padding(.horizontal, 8)
                    .frame(height: 26)
                    .background(Palette.ink.opacity(hover.on ? 0.1 : 0.06), in: Capsule())
                    .help("Put back on the desktop")
                Spacer()
                    .accessibilityLabel("Put back on the desktop: \(item.note.title)")
                Button(action: onDelete) { Image(systemName: "trash") }
                    .buttonStyle(IconButton())
                    .help("Delete forever")
                    .accessibilityLabel("Delete forever: \(item.note.title)")
            }
            .opacity(hover.on ? 1 : 0.65)
        }
        .padding(EdgeInsets(top: 18, leading: 16, bottom: 10, trailing: 8))
        .frame(maxWidth: .infinity, minHeight: 156, alignment: .topLeading)
        .background(LinearGradient(colors: [Palette.paperTop, Palette.paper], startPoint: .top, endPoint: .bottom))
        .overlay(
            RadialGradient(colors: [Color(hex: 0x3a2210).opacity(0.45), Color(hex: 0x8a5a2a).opacity(0.12), .clear],
                           center: .bottomLeading, startRadius: 0, endRadius: 110)
                .allowsHitTesting(false)
        )
        .compositingGroup()
        .shadow(color: Palette.shadow.opacity(0.16), radius: 1, y: 1)
        .shadow(color: Palette.shadow.opacity(0.14), radius: 10, y: 8)
        .onHover { hover.on = $0 }
        .accessibilityElement(children: .contain)
    }
}
