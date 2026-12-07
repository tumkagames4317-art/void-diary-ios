import Foundation

enum Region: String, Codable, CaseIterable, Identifiable {
    case mosreg
    case moscow

    var id: String { rawValue }

    var title: String {
        switch self {
        case .mosreg: return "Московская область"
        case .moscow: return "Москва (МЭШ)"
        }
    }

    var hint: String {
        switch self {
        case .mosreg: return "myschool.mosreg.ru, вход через Госуслуги"
        case .moscow: return "school.mos.ru, вход через mos.ru или Госуслуги"
        }
    }

    var api: String {
        switch self {
        case .mosreg: return "https://authedu.mosreg.ru"
        case .moscow: return "https://school.mos.ru"
        }
    }

    var loginURL: String {
        switch self {
        case .mosreg: return "https://authedu.mosreg.ru/v3/auth/esia/login?redirect_url=dnevnik-myschool://authRegionRedirect"
        case .moscow: return "https://school.mos.ru/"
        }
    }

    var cookieHosts: [String] {
        switch self {
        case .mosreg: return ["myschool.mosreg.ru", "mosreg.ru", "authedu.mosreg.ru"]
        case .moscow: return ["dnevnik.mos.ru", "mos.ru", "school.mos.ru"]
        }
    }
}

struct Session: Codable {
    var region: Region
    var token: String
    var refresh: String?
    var profileId: Int64
    var studentId: Int64
    var personGuid: String
    var name: String
    var className: String
    var school: String
    // «Сетевой город»: kind == "net"
    var kind: String?
    var netBase: String?
    var netAt: String?
    var netCookies: String?
    var netStudent: String?
    var netYear: String?

    var isNet: Bool { kind == "net" }
    var serviceTitle: String { isNet ? "Сетевой город" : "Моя школа" }
}

protocol Syncable {
    var id: String { get }
    var custom: Bool { get set }
    var edited: Bool { get set }
}

struct Lesson: Codable, Identifiable, Hashable, Syncable {
    var id: String
    var date: String        // yyyy-MM-dd
    var start: String       // HH:mm
    var end: String
    var subject: String
    var room: String
    var teacher: String
    var cancelled: Bool
    var custom: Bool
    var edited: Bool
}

struct Homework: Codable, Identifiable, Hashable, Syncable {
    var id: String
    var subject: String
    var text: String
    var due: String         // yyyy-MM-dd
    var done: Bool
    var custom: Bool
    var edited: Bool
}

struct Mark: Codable, Identifiable, Hashable, Syncable {
    var id: String
    var subject: String
    var value: String
    var weight: Int
    var date: String        // yyyy-MM-dd
    var note: String
    var custom: Bool
    var edited: Bool

    var number: Double? {
        let digits = value.filter { $0.isNumber }
        guard let first = digits.first, let n = Int(String(first)), n >= 1, n <= 5 else { return nil }
        return Double(n)
    }
}

struct Snapshot: Codable {
    var lessons: [Lesson] = []
    var homework: [Homework] = []
    var marks: [Mark] = []
    var deleted: [String] = []
    var doneLocal: [String: Bool] = [:]
    var lastSync: Date?
}

func mergeRemote<T: Syncable>(local: [T], remote: [T], deleted: Set<String>) -> [T] {
    var out: [T] = local.filter { $0.custom || $0.edited }
    var have = Set(out.map { $0.id })
    for r in remote {
        if deleted.contains(r.id) || have.contains(r.id) { continue }
        out.append(r)
        have.insert(r.id)
    }
    return out
}

enum D {
    static let iso: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    static let hm: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "HH:mm"
        return f
    }()

    static var cal: Calendar {
        var c = Calendar(identifier: .iso8601)
        c.locale = Locale(identifier: "ru_RU")
        c.firstWeekday = 2
        return c
    }

    static func str(_ d: Date) -> String { iso.string(from: d) }
    static func date(_ s: String) -> Date? { iso.date(from: s) }

    static func monday(_ d: Date) -> Date {
        let c = cal
        let comps = c.dateComponents([.yearForWeekOfYear, .weekOfYear], from: d)
        return c.date(from: comps) ?? d
    }

    static func add(_ d: Date, days: Int) -> Date {
        cal.date(byAdding: .day, value: days, to: d) ?? d
    }

    static func time(_ s: String) -> Date {
        hm.date(from: s) ?? hm.date(from: "08:00") ?? Date()
    }

    static func time(_ d: Date) -> String { hm.string(from: d) }

    static let dayLong: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "ru_RU")
        f.dateFormat = "EEEE, d MMMM"
        return f
    }()

    static let dayShort: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "ru_RU")
        f.dateFormat = "EE"
        return f
    }()

    static let dayNum: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "ru_RU")
        f.dateFormat = "d"
        return f
    }()

    static let dayMonth: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "ru_RU")
        f.dateFormat = "d MMM"
        return f
    }()

    static func pretty(_ s: String) -> String {
        guard let d = date(s) else { return s }
        return dayMonth.string(from: d)
    }
}

func weightedAverage(_ marks: [Mark]) -> Double? {
    var sum = 0.0
    var w = 0.0
    for m in marks {
        if let n = m.number {
            let k = Double(max(1, m.weight))
            sum += n * k
            w += k
        }
    }
    if w == 0 { return nil }
    return sum / w
}

func fmtAvg(_ v: Double?) -> String {
    guard let v = v else { return "—" }
    return String(format: "%.2f", v).replacingOccurrences(of: ".", with: ",")
}
