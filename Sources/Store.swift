import Foundation
import UserNotifications

struct Note: Codable, Identifiable, Equatable {
    var id: String
    var title: String
    var dueAt: Date?
    var remindMinutes: Int?   // minutes before dueAt; nil = no reminder
    var x: Double?            // window origin on screen, saved when the note is dragged
    var y: Double?
    // Look. nil means "follow the default in Settings".
    var color: String?
    var tape: String?
    var tapeTint: String?
    var width: Double?
    var height: Double?
    var opacity: Double?
    var stickers: [Sticker]?
    var strokes: [Stroke]?
    var from: String?         // "claude" when Claude wrote it

    var remindAt: Date? {
        guard let dueAt, let remindMinutes else { return nil }
        return dueAt.addingTimeInterval(TimeInterval(-remindMinutes * 60))
    }
}

struct Sticker: Codable, Equatable, Identifiable {
    var id = UUID().uuidString
    var emoji: String
    var x: Double          // 0...1 across the note
    var y: Double
    var rotation: Double
    var scale: Double = 1
}

struct Stroke: Codable, Equatable {
    var color: String
    var width: Double
    var points: [Double]   // x, y pairs, 0...1 of the note so drawings survive a resize
}

@MainActor
final class Store: ObservableObject {
    @Published private(set) var notes: [Note] = []
    @Published private(set) var burned: [BurnedNote] = []   // the archive: newest first
    @Published var notice: String?

    private let url: URL
    private var burnedURL: URL { url.deletingLastPathComponent().appendingPathComponent("burned.json") }
    private let useReminders: Bool

    nonisolated static var defaultURL: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("BurnNotes", isDirectory: true)
            .appendingPathComponent("notes.json")
    }

    init(url: URL = Store.defaultURL, useReminders: Bool = true) {
        self.url = url
        self.useReminders = useReminders
        notes = load(url) ?? []
        burned = load(burnedURL) ?? []
    }

    func note(_ id: String) -> Note? { notes.first { $0.id == id } }

    private func load<T: Decodable>(_ file: URL) -> T? {
        guard let data = try? Data(contentsOf: file) else { return nil }
        if let decoded = try? JSONDecoder().decode(T.self, from: data) { return decoded }
        // Unreadable file: keep it aside instead of overwriting it on the next save.
        let aside = file.deletingPathExtension()
            .appendingPathExtension("unreadable-\(Int(Date().timeIntervalSince1970)).json")
        try? FileManager.default.moveItem(at: file, to: aside)
        notice = "Some saved notes could not be read. The file was kept at \(aside.path)."
        return nil
    }

    private func write<T: Encodable>(_ value: T, to file: URL) {
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(value).write(to: file, options: .atomic)
        } catch {
            notice = "Could not save notes: \(error.localizedDescription)"
        }
    }

    private func save() { write(notes, to: url) }
    private func saveBurned() { write(burned, to: burnedURL) }

    private func edit(_ id: String, reschedule: Bool = false, _ change: (inout Note) -> Void) {
        guard let i = notes.firstIndex(where: { $0.id == id }) else { return }
        change(&notes[i])
        save()
        if reschedule && useReminders { Reminders.schedule(notes[i]) }
    }

    @discardableResult
    func create(title: String = "", x: Double? = nil, y: Double? = nil, id: String? = nil, from: String? = nil) -> Note {
        // A caller-chosen id (so Claude can refer to the note it made) must be short, plain and unused.
        let usable = id.flatMap { $0.count <= 64 && $0.allSatisfy { $0.isLetter || $0.isNumber || $0 == "-" } && self.note($0) == nil ? $0 : nil }
        var note = Note(id: usable ?? UUID().uuidString, title: String(title.prefix(500)), x: x, y: y)
        note.from = from
        notes.append(note)
        save()
        return note
    }

    func setTitle(_ id: String, _ title: String) {
        edit(id, reschedule: true) { $0.title = String(title.prefix(500)) }
    }

    func setDue(_ id: String, dueAt: Date?, remindMinutes: Int?) {
        edit(id, reschedule: true) {
            $0.dueAt = dueAt
            $0.remindMinutes = dueAt == nil ? nil : remindMinutes
        }
    }

    func restyle(_ id: String, _ change: (inout Note) -> Void) { edit(id, change) }

    func restyleAll(_ change: (inout Note) -> Void) {
        for i in notes.indices { change(&notes[i]) }
        save()
    }

    func move(_ id: String, x: Double, y: Double) {
        edit(id) { $0.x = x; $0.y = y }
    }

    /// Takes the note off the desktop. Notes with words in them go to the archive; blank ones just go.
    func burn(_ id: String) {
        guard let note = note(id) else { return }
        notes.removeAll { $0.id == id }
        save()
        if useReminders { Reminders.cancel(id) }
        guard !note.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        burned.insert(BurnedNote(note: note, burnedAt: Date()), at: 0)
        saveBurned()
    }

    /// Puts an archived note back on the desktop, where it was.
    func restore(_ id: String) {
        guard let item = burned.first(where: { $0.id == id }) else { return }
        burned.removeAll { $0.id == id }
        saveBurned()
        notes.append(item.note)
        save()
        if useReminders { Reminders.schedule(item.note) }
    }

    func deleteForever(_ id: String) {
        burned.removeAll { $0.id == id }
        saveBurned()
    }

    func emptyArchive() {
        burned.removeAll()
        saveBurned()
    }
}

struct BurnedNote: Codable, Identifiable, Equatable {
    var note: Note
    var burnedAt: Date
    var id: String { note.id }
}

/// Reminders are scheduled with macOS, so they fire even when the app is closed.
enum Reminders {
    static func requestPermission() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false
    }

    static func schedule(_ note: Note) {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [note.id])
        guard let at = note.remindAt, at > Date() else { return }

        let content = UNMutableNotificationContent()
        content.title = note.title.isEmpty ? "Burn note" : note.title
        if let due = note.dueAt { content.body = "Due " + Format.due(due) }
        content.sound = .default

        let parts = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute, .second], from: at)
        center.add(UNNotificationRequest(identifier: note.id, content: content,
                                         trigger: UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)))
    }

    static func cancel(_ id: String) {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [id])
        center.removeDeliveredNotifications(withIdentifiers: [id])
    }
}

enum Format {
    static func due(_ date: Date) -> String {
        date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).hour().minute())
    }
}

/// Run with --selftest: checks reminder maths, saving, positions and the unreadable-file guard.
@MainActor
enum SelfTest {
    static func run() {
        // Links from Claude: a chosen id is used once, a bad or taken one falls back to a fresh id.
        let linkStore = Store(url: FileManager.default.temporaryDirectory
            .appendingPathComponent("bn-links-\(UUID().uuidString)/notes.json"), useReminders: false)
        let fromClaude = linkStore.create(title: "hi", id: "abc-123", from: "claude")
        precondition(fromClaude.id == "abc-123" && fromClaude.from == "claude", "Claude's note keeps its id and source")
        precondition(linkStore.create(title: "again", id: "abc-123").id != "abc-123", "a taken id is not reused")
        precondition(linkStore.create(title: "bad", id: "../../etc").id != "../../etc", "an unsafe id is not used")
        precondition(Desk.parse(URL(string: "burnnotes://new?text=Buy%20milk&from=claude&id=x1")!) == .new("Buy milk", id: "x1", due: nil, from: "claude"),
                     "new-note link parses")
        precondition(Desk.parse(URL(string: "burnnotes://new?text=%20%20")!) == nil, "an empty note link is ignored")
        precondition(Desk.parse(URL(string: "burnnotes://new?text=hi&from=evil")!) == .new("hi", id: nil, due: nil, from: nil),
                     "only Claude can be named as the source")
        precondition(Desk.parse(URL(string: "burnnotes://burn?id=x1")!) == .burn("x1"), "burn link parses")
        precondition(Desk.parse(URL(string: "https://example.com/new?text=hi")!) == nil, "other schemes are ignored")

        // Flutter: no push from inside the paper or beyond reach; faster and closer pushes harder; it settles.
        precondition(FlutterState.impulse(distance: 0, vx: 10, lever: 1) == 0, "no flutter while over the note")
        precondition(FlutterState.impulse(distance: 45, vx: 10, lever: 1) == 0, "no flutter out of reach")
        precondition(abs(FlutterState.impulse(distance: 5, vx: 10, lever: 1)) > abs(FlutterState.impulse(distance: 30, vx: 10, lever: 1)),
                     "closer passes push harder")
        precondition(FlutterState.impulse(distance: 5, vx: 50, lever: 1) == FlutterState.impulse(distance: 5, vx: 14, lever: 1),
                     "cursor speed is clamped")
        let swing = FlutterState()
        swing.push(120)
        for _ in 0..<720 { swing.step(1.0 / 120) }
        precondition(swing.resting && swing.angle == 0, "a fluttered note settles back to rest")

        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("burn-notes-test-\(UUID().uuidString)")
        let file = dir.appendingPathComponent("notes.json")
        defer { try? FileManager.default.removeItem(at: dir) }

        let due = Date(timeIntervalSince1970: 2_000_000_000)
        let store = Store(url: file, useReminders: false)
        let n = store.create(title: "Pay rent", x: 100, y: 200)
        store.setDue(n.id, dueAt: due, remindMinutes: 15)
        precondition(store.note(n.id)?.remindAt == due.addingTimeInterval(-900), "reminder 15 min before due")

        store.setDue(n.id, dueAt: nil, remindMinutes: 60)
        precondition(store.note(n.id)?.remindMinutes == nil, "no due time means no reminder")

        store.restyle(n.id) {
            $0.color = "mint"; $0.width = 300; $0.height = 200
            $0.stickers = [Sticker(emoji: "🔥", x: 0.5, y: 0.5, rotation: 8)]
            $0.strokes = [Stroke(color: "ink", width: 3, points: [0.1, 0.1, 0.9, 0.9])]
        }
        store.move(n.id, x: 300, y: 400)
        store.setTitle(n.id, String(repeating: "a", count: 900))
        precondition(store.note(n.id)?.title.count == 500, "title is capped")

        let reloaded = Store(url: file, useReminders: false)
        precondition(reloaded.notes == store.notes, "notes survive a reload")
        precondition(reloaded.note(n.id)?.x == 300 && reloaded.note(n.id)?.y == 400, "position is saved")
        precondition(reloaded.note(n.id)?.stickers?.first?.emoji == "🔥" && reloaded.note(n.id)?.strokes?.count == 1,
                     "stickers and drawings are saved")
        precondition("abc".stableHash == "abc".stableHash && "abc".stableHash != "abd".stableHash, "stable hash")
        let legacy = try! JSONDecoder().decode([Note].self, from: Data(#"[{"id":"a","title":"old","tilt":1.2}]"#.utf8))
        precondition(legacy.first?.color == nil, "notes saved by older versions still load")

        store.burn(n.id)
        let afterBurn = Store(url: file, useReminders: false)
        precondition(afterBurn.notes.isEmpty, "burned notes leave the desktop")
        precondition(afterBurn.burned.map(\.id) == [n.id], "burned notes are kept in the archive")

        store.restore(n.id)
        precondition(store.note(n.id)?.x == 300 && store.burned.isEmpty, "restore puts it back where it was")

        let blank = store.create()
        store.burn(blank.id)
        precondition(store.burned.isEmpty, "blank notes are not archived")

        store.burn(n.id)
        store.deleteForever(n.id)
        precondition(Store(url: file, useReminders: false).burned.isEmpty, "delete forever empties the archive")

        try! Data("not json".utf8).write(to: file)
        let broken = Store(url: file, useReminders: false)
        precondition(broken.notes.isEmpty && broken.notice != nil, "unreadable file is reported")
        precondition(!FileManager.default.fileExists(atPath: file.path), "unreadable file is moved aside, not overwritten")

        let field = BurnField(seed: 7)
        precondition(field.values.allSatisfy { $0 >= 0 && $0 <= 1 }, "burn field is normalised")

        print("selftest passed")
    }
}
