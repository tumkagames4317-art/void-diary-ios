import Foundation
import Security
import SwiftUI

enum Keychain {
    static let service = "com.voiddiary.app.session"

    static func save(_ data: Data) {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                kSecAttrService as String: service,
                                kSecAttrAccount as String: "session"]
        SecItemDelete(q as CFDictionary)
        var add = q
        add[kSecValueData as String] = data
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(add as CFDictionary, nil)
    }

    static func load() -> Data? {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                kSecAttrService as String: service,
                                kSecAttrAccount as String: "session",
                                kSecReturnData as String: true,
                                kSecMatchLimit as String: kSecMatchLimitOne]
        var out: AnyObject?
        if SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess { return out as? Data }
        return nil
    }

    static func clear() {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                kSecAttrService as String: service,
                                kSecAttrAccount as String: "session"]
        SecItemDelete(q as CFDictionary)
    }
}

@MainActor
final class AppModel: ObservableObject {
    @Published var session: Session?
    @Published var lessons: [Lesson] = []
    @Published var homework: [Homework] = []
    @Published var marks: [Mark] = []
    @Published var lastSync: Date?
    @Published var syncing = false
    @Published var status = ""

    private var deleted = Set<String>()
    private var doneLocal: [String: Bool] = [:]

    private var fileURL: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("diary.json")
    }

    init() {
        if let d = Keychain.load(), let s = try? JSONDecoder().decode(Session.self, from: d) {
            session = s
        }
        if let d = try? Data(contentsOf: fileURL), let snap = try? JSONDecoder().decode(Snapshot.self, from: d) {
            lessons = snap.lessons
            homework = snap.homework
            marks = snap.marks
            deleted = Set(snap.deleted)
            doneLocal = snap.doneLocal
            lastSync = snap.lastSync
        }
    }

    func persist() {
        let snap = Snapshot(lessons: lessons, homework: homework, marks: marks,
                            deleted: Array(deleted), doneLocal: doneLocal, lastSync: lastSync)
        if let d = try? JSONEncoder().encode(snap) { try? d.write(to: fileURL, options: .atomic) }
    }

    func setSession(_ s: Session?) {
        session = s
        if let s = s, let d = try? JSONEncoder().encode(s) { Keychain.save(d) } else { Keychain.clear() }
    }

    func logout() {
        setSession(nil)
        lessons = []
        homework = []
        marks = []
        deleted = []
        doneLocal = [:]
        lastSync = nil
        status = ""
        persist()
    }

    func resetEdits() {
        lessons = lessons.filter { !$0.custom && !$0.edited }
        homework = homework.filter { !$0.custom && !$0.edited }
        marks = marks.filter { !$0.custom && !$0.edited }
        deleted = []
        doneLocal = [:]
        persist()
        Task { await refresh() }
    }

    // MARK: - sync

    func refresh() async {
        guard let s = session, !syncing else { return }
        syncing = true
        status = "обновляю…"
        var problems: [String] = []
        if s.isNet {
            do {
                let api = NetApi(session: s)
                let r = try await api.fetchAll()
                if r.session.netStudent != s.netStudent || r.session.netYear != s.netYear { setSession(r.session) }
                lessons = mergeRemote(local: lessons, remote: r.lessons, deleted: deleted)
                homework = mergeRemote(local: homework, remote: r.homework, deleted: deleted)
                marks = mergeRemote(local: marks, remote: r.marks, deleted: deleted)
            } catch {
                problems.append(error.localizedDescription)
                if let e = error as? ApiError, case .expired = e { problems.append("Выйди и войди заново на странице «Сетевого города».") }
            }
            lastSync = problems.isEmpty ? Date() : lastSync
            status = problems.joined(separator: "\n")
            syncing = false
            persist()
            return
        }
        let api = EpguApi(ep: s.ep ?? [:])
        await api.warmUp()
        let today = Date()
        let from = D.add(D.monday(today), days: -14)
        let to = D.add(D.monday(today), days: 34)
        do {
            let r = try await api.schedule(from: from, to: to)
            lessons = mergeRemote(local: lessons, remote: r, deleted: deleted)
        } catch {
            problems.append("расписание: " + error.localizedDescription)
        }
        do {
            let r = try await api.homework(from: D.add(today, days: -21), to: D.add(today, days: 28))
            homework = mergeRemote(local: homework, remote: r, deleted: deleted)
        } catch {
            problems.append("домашка: " + error.localizedDescription)
        }
        do {
            let r = try await api.marks()
            marks = mergeRemote(local: marks, remote: r, deleted: deleted)
        } catch {
            problems.append("оценки: " + error.localizedDescription)
        }
        if api.ep != (s.ep ?? [:]) {
            var ns = s
            ns.ep = api.ep
            setSession(ns)
        }
        if problems.contains(where: { $0.contains("сессия истекла") }) {
            problems.append("Выйди и войди заново через Госуслуги.")
        }
        if problems.count < 3 { lastSync = Date() }
        status = problems.joined(separator: "\n")
        syncing = false
        persist()
    }

    func refreshIfStale() {
        if let l = lastSync, Date().timeIntervalSince(l) < 600 { return }
        Task { await refresh() }
    }

    // MARK: - lessons

    func lessons(on day: Date) -> [Lesson] {
        let key = D.str(day)
        return lessons.filter { $0.date == key }.sorted { $0.start < $1.start }
    }

    func save(lesson: Lesson) {
        var l = lesson
        if let i = lessons.firstIndex(where: { $0.id == l.id }) {
            if !l.custom { l.edited = true }
            lessons[i] = l
        } else {
            l.custom = true
            lessons.append(l)
        }
        persist()
    }

    func delete(lesson: Lesson) {
        lessons.removeAll { $0.id == lesson.id }
        if !lesson.custom { deleted.insert(lesson.id) }
        persist()
    }

    // MARK: - homework

    func isDone(_ h: Homework) -> Bool { doneLocal[h.id] ?? h.done }

    func toggleDone(_ h: Homework) {
        doneLocal[h.id] = !isDone(h)
        objectWillChange.send()
        persist()
    }

    func save(homework hw: Homework) {
        var h = hw
        if let i = homework.firstIndex(where: { $0.id == h.id }) {
            if !h.custom { h.edited = true }
            homework[i] = h
        } else {
            h.custom = true
            homework.append(h)
        }
        persist()
    }

    func delete(homework h: Homework) {
        homework.removeAll { $0.id == h.id }
        if !h.custom { deleted.insert(h.id) }
        persist()
    }

    // MARK: - marks

    func save(mark: Mark) {
        var m = mark
        if let i = marks.firstIndex(where: { $0.id == m.id }) {
            if !m.custom { m.edited = true }
            marks[i] = m
        } else {
            m.custom = true
            marks.append(m)
        }
        persist()
    }

    func delete(mark m: Mark) {
        marks.removeAll { $0.id == m.id }
        if !m.custom { deleted.insert(m.id) }
        persist()
    }

    var subjects: [String] {
        var set = Set<String>()
        for m in marks { set.insert(m.subject) }
        for l in lessons { set.insert(l.subject) }
        for h in homework { set.insert(h.subject) }
        return set.sorted()
    }
}
