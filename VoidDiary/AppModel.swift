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

/// Три слоя на каждый тип данных:
/// loc — то, что человек записал руками (локальное хранилище, импорт его не трогает),
/// rem — последняя загрузка из «Моей школы» / «Сетевого города»,
/// ovl — правки поверх загрузки и записи, добавленные в режиме «только онлайн».
struct Layer<T: Codable>: Codable {
    var loc: [T] = []
    var ovl: [T] = []
    var rem: [T] = []
}

enum Source: Int {
    case local = 0, online = 1, both = 2
    var title: String {
        switch self {
        case .local: return "Локально"
        case .online: return "Онлайн"
        case .both: return "Оба"
        }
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
    /// откуда брать: [расписание, домашка, оценки]
    @Published var sources: [Source] = [.both, .both, .both]
    @Published var localOnly = UserDefaults.standard.bool(forKey: "localOnly")
    @Published var sourcesAsked = UserDefaults.standard.bool(forKey: "srcAsked")

    private var deleted = Set<String>()
    private var doneLocal: [String: Bool] = [:]
    private var lay = Layer<Lesson>()
    private var hLay = Layer<Homework>()
    private var mLay = Layer<Mark>()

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
            deleted = Set(snap.deleted)
            doneLocal = snap.doneLocal
            lastSync = snap.lastSync
            if let l = snap.lay, let h = snap.hLay, let m = snap.mLay {
                lay = l; hLay = h; mLay = m
            } else {
                // старый формат: всё в одном списке. Свои записи — в локальное хранилище,
                // правки чужих — в оверлей, остальное — загруженное.
                lay = Self.migrate(snap.lessons)
                hLay = Self.migrate(snap.homework)
                mLay = Self.migrate(snap.marks)
            }
            if let m = snap.modes, m.count == 3 { sources = m.map { Source(rawValue: $0) ?? .both } }
        }
        rebuild()
    }

    private static func migrate<T: Syncable & Codable>(_ all: [T]) -> Layer<T> {
        var l = Layer<T>()
        for x in all {
            if x.custom { l.loc.append(x) }
            else if x.edited { l.ovl.append(x) }
            else { l.rem.append(x) }
        }
        return l
    }

    func persist() {
        let snap = Snapshot(lessons: [], homework: [], marks: [], deleted: Array(deleted),
                            doneLocal: doneLocal, lastSync: lastSync,
                            lay: lay, hLay: hLay, mLay: mLay, modes: sources.map { $0.rawValue })
        if let d = try? JSONEncoder().encode(snap) { try? d.write(to: fileURL, options: .atomic) }
    }

    // MARK: - слои

    private func effective<T: Syncable>(_ l: Layer<T>, _ mode: Source) -> [T] {
        if mode == .local { return l.loc }
        let online = mergeRemote(local: l.ovl, remote: l.rem, deleted: deleted)
        if mode == .online { return online }
        let have = Set(online.map { $0.id })
        return online + l.loc.filter { !have.contains($0.id) }
    }

    private static func norm(_ s: String) -> String {
        String(s.lowercased().filter { $0.isLetter || $0.isNumber })
    }

    private func rebuild() {
        lessons = effective(lay, sources[0])
        var hw = effective(hLay, sources[1])
        if sources[1] == .both {
            // одна и та же домашка и там, и там — оставляем свою
            let mine = Set(hLay.loc.map { Self.norm($0.subject) + "|" + $0.due + "|" + Self.norm($0.text) })
            let locIds = Set(hLay.loc.map { $0.id })
            hw = hw.filter { h in
                locIds.contains(h.id) || !mine.contains(Self.norm(h.subject) + "|" + h.due + "|" + Self.norm(h.text))
            }
        }
        homework = hw
        marks = effective(mLay, sources[2])
    }

    func setSource(_ i: Int, _ s: Source) {
        sources[i] = s
        rebuild()
        persist()
    }

    func finishSourcesSetup() {
        sourcesAsked = true
        UserDefaults.standard.set(true, forKey: "srcAsked")
    }

    func enterLocalOnly() {
        localOnly = true
        UserDefaults.standard.set(true, forKey: "localOnly")
        sources = [.local, .local, .local]
        finishSourcesSetup()
        rebuild()
        persist()
    }

    func setSession(_ s: Session?) {
        session = s
        if let s = s, let d = try? JSONEncoder().encode(s) { Keychain.save(d) } else { Keychain.clear() }
    }

    /// Выход из аккаунта: загруженное и правки поверх него стираются, своё локальное хранилище остаётся.
    func logout() {
        setSession(nil)
        lay.rem = []; lay.ovl = []
        hLay.rem = []; hLay.ovl = []
        mLay.rem = []; mLay.ovl = []
        deleted = []
        lastSync = nil
        status = ""
        localOnly = false
        UserDefaults.standard.set(false, forKey: "localOnly")
        UserDefaults.standard.set(false, forKey: "srcAsked")
        sourcesAsked = false
        rebuild()
        persist()
    }

    /// Сбрасывает только правки поверх загрузки. Локальное хранилище не трогает.
    func resetEdits() {
        lay.ovl = []; hLay.ovl = []; mLay.ovl = []
        deleted = []
        doneLocal = [:]
        rebuild()
        persist()
        Task { await refresh() }
    }

    func clearLocal() {
        lay.loc = []; hLay.loc = []; mLay.loc = []
        rebuild()
        persist()
    }

    var localCount: Int { lay.loc.count + hLay.loc.count + mLay.loc.count }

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
                lay.rem = r.lessons
                hLay.rem = r.homework
                mLay.rem = r.marks
            } catch {
                problems.append(error.localizedDescription)
                if let e = error as? ApiError, case .expired = e { problems.append("Выйди и войди заново на странице «Сетевого города».") }
            }
            lastSync = problems.isEmpty ? Date() : lastSync
            status = problems.joined(separator: "\n")
            syncing = false
            rebuild()
            persist()
            return
        }
        let api = EpguApi(ep: s.ep ?? [:])
        await api.warmUp()
        let today = Date()
        let from = D.add(D.monday(today), days: -14)
        let to = D.add(D.monday(today), days: 34)
        do {
            lay.rem = try await api.schedule(from: from, to: to)
        } catch {
            problems.append("расписание: " + error.localizedDescription)
        }
        do {
            hLay.rem = try await api.homework(from: D.add(today, days: -21), to: D.add(today, days: 28))
        } catch {
            problems.append("домашка: " + error.localizedDescription)
        }
        do {
            mLay.rem = try await api.marks()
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
        rebuild()
        persist()
    }

    func refreshIfStale() {
        if let l = lastSync, Date().timeIntervalSince(l) < 600 { return }
        Task { await refresh() }
    }

    // MARK: - общие правила записи

    private func upsert<T: Syncable>(_ item: T, _ l: inout Layer<T>, _ mode: Source) {
        var x = item
        if let i = l.loc.firstIndex(where: { $0.id == x.id }) { l.loc[i] = x; return }
        if let i = l.ovl.firstIndex(where: { $0.id == x.id }) {
            if !x.custom { x.edited = true }
            l.ovl[i] = x
            return
        }
        if l.rem.contains(where: { $0.id == x.id }) {
            x.edited = true
            l.ovl.append(x)
            return
        }
        x.custom = true
        if mode == .online { l.ovl.append(x) } else { l.loc.append(x) }
    }

    private func remove<T: Syncable>(_ id: String, _ l: inout Layer<T>) {
        l.loc.removeAll { $0.id == id }
        l.ovl.removeAll { $0.id == id }
        if l.rem.contains(where: { $0.id == id }) { deleted.insert(id) }
    }

    // MARK: - lessons

    func lessons(on day: Date) -> [Lesson] {
        let key = D.str(day)
        return lessons.filter { $0.date == key }.sorted { $0.start < $1.start }
    }

    func save(lesson: Lesson) {
        upsert(lesson, &lay, sources[0])
        rebuild(); persist()
    }

    func delete(lesson: Lesson) {
        remove(lesson.id, &lay)
        rebuild(); persist()
    }

    // MARK: - homework

    func isDone(_ h: Homework) -> Bool { doneLocal[h.id] ?? h.done }

    func toggleDone(_ h: Homework) {
        doneLocal[h.id] = !isDone(h)
        objectWillChange.send()
        persist()
    }

    func save(homework hw: Homework) {
        upsert(hw, &hLay, sources[1])
        rebuild(); persist()
    }

    func delete(homework h: Homework) {
        remove(h.id, &hLay)
        rebuild(); persist()
    }

    // MARK: - marks

    func save(mark: Mark) {
        upsert(mark, &mLay, sources[2])
        rebuild(); persist()
    }

    func delete(mark m: Mark) {
        remove(m.id, &mLay)
        rebuild(); persist()
    }

    var subjects: [String] {
        var set = Set<String>()
        for m in marks { set.insert(m.subject) }
        for l in lessons { set.insert(l.subject) }
        for h in homework { set.insert(h.subject) }
        return set.sorted()
    }
}
