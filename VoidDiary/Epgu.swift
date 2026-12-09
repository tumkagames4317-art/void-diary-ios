import SwiftUI
import WebKit
import CryptoKit

// «Моя школа» для всех регионов: вход через Госуслуги (ЕСИА) и данные из api/myschool/v1|v2.
// Повторяет поток мобильного клиента «Моя школа»: sign -> fat_code -> te -> saveToken -> cookie-сессия.

enum Http {
    static let userAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 15_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/15.0 Mobile/15E148 Safari/604.1"

    static func parse(_ d: Data) throws -> Any {
        var text = String(data: d, encoding: .utf8) ?? ""
        if text.hasPrefix("\u{feff}") { text.removeFirst() }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("<") { throw ApiError.bad("сервер вернул веб-страницу вместо данных (возможно, нужен повторный вход)") }
        guard let data = trimmed.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) else {
            throw ApiError.bad("не получилось разобрать ответ сервера")
        }
        return obj
    }
}

struct EpguBegin {
    var url: URL
    var state: [String: String]
}

struct EpguResp {
    var code: Int
    var body: String
    var cookies: [String: String]
}

final class EpguNoRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

enum EpguHttp {
    static let ua = "mp_gosuslugi_android_school/5.3.0.486"

    static let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.httpShouldSetCookies = false
        c.httpCookieAcceptPolicy = .never
        c.timeoutIntervalForRequest = 25
        return URLSession(configuration: c, delegate: EpguNoRedirect(), delegateQueue: nil)
    }()

    static func send(_ method: String, _ url: String, body: String? = nil,
                     contentType: String? = nil, cookie: String? = nil) async throws -> EpguResp {
        guard let u = URL(string: url) else { throw ApiError.bad("плохой адрес") }
        var req = URLRequest(url: u)
        req.httpMethod = method
        req.setValue(ua, forHTTPHeaderField: "User-Agent")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        if let c = cookie, !c.isEmpty { req.setValue(c, forHTTPHeaderField: "Cookie") }
        if let b = body {
            req.httpBody = Data(b.utf8)
            if let ct = contentType { req.setValue(ct, forHTTPHeaderField: "Content-Type") }
        }
        let (data, resp) = try await session.data(for: req)
        guard let h = resp as? HTTPURLResponse else { throw ApiError.bad("нет ответа от сервера") }
        var hdrs: [String: String] = [:]
        for (k, v) in h.allHeaderFields {
            if let ks = k as? String, let vs = v as? String { hdrs[ks] = vs }
        }
        var cookies: [String: String] = [:]
        for ck in HTTPCookie.cookies(withResponseHeaderFields: hdrs, for: u) { cookies[ck.name] = ck.value }
        return EpguResp(code: h.statusCode, body: String(data: data, encoding: .utf8) ?? "", cookies: cookies)
    }
}

func epguObj(_ body: String) -> JSON {
    guard let d = body.data(using: .utf8),
          let o = try? JSONSerialization.jsonObject(with: d, options: [.fragmentsAllowed]) as? JSON else { return [:] }
    return o
}

final class EpguApi {
    var ep: [String: String]

    static let scope = "http://esia.gosuslugi.ru/usr_inf?mode=w http://esia.gosuslugi.ru/usr_sec?mode=w"
    static let model = "iPhone"

    init(ep: [String: String]) {
        self.ep = ep
    }

    // MARK: - вход

    static func entToken(_ dev: String) -> String {
        let rnd = UUID().uuidString.lowercased()
        let s = "{\"persistent\":{\"device_id\":\"\(dev)\"},\"rnd_id\":\"\(rnd)\",\"app_name\":\"MP_SCHOOL\",\"phone_model\":\"\(model)\",\"os_type\":\"android\",\"os_version\":\"14\"}"
        return Data(s.utf8).base64EncodedString()
    }

    static func verifier() -> String {
        let chars = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        var out = ""
        for _ in 0..<43 { out.append(chars[Int.random(in: 0..<chars.count)]) }
        return out
    }

    static func challenge(_ v: String) -> String {
        let digest = SHA256.hash(data: Data(v.utf8))
        return Data(digest).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    static func begin() async throws -> EpguBegin {
        let dev = UUID().uuidString.lowercased()
        let ent = entToken(dev)
        _ = try? await EpguHttp.send("GET", "https://esia.gosuslugi.ru/esia-rs/api/public/v1/trm/ping?deviceId=" + urlEnc(ent))
        let r = try await EpguHttp.send("POST", "https://www.gosuslugi.ru/auth-provider/mobile/sign",
                                        body: "{\"scope\":\"\(scope)\",\"client_id\":\"PGU\"}",
                                        contentType: "application/json")
        let o = epguObj(r.body)
        let sec = o.str("secret")
        let tm = o.str("time")
        let st = o.str("stateMarker")
        if sec.isEmpty || tm.isEmpty {
            throw ApiError.bad("Госуслуги не выдали подпись для входа (auth-provider/mobile/sign, HTTP \(r.code))")
        }
        let ver = verifier()
        var s = "https://esia.gosuslugi.ru/aas/oauth2/fc?client_id=PGU&client_secret=" + urlEnc(sec)
        s += "&redirect_uri=" + urlEnc("gosuslugi-school://delegatedauth")
        s += "&scope=" + scope.replacingOccurrences(of: " ", with: "%20")
        s += "&response_type=fat_code&state=" + urlEnc(st)
        s += "&timestamp=" + tm.replacingOccurrences(of: "+", with: "%2B").replacingOccurrences(of: " ", with: "+")
        s += "&code_challenge=" + urlEnc(challenge(ver))
        s += "&code_challenge_method=S256&instanceId=" + urlEnc(ent)
        guard let url = URL(string: s) else { throw ApiError.bad("не получилось собрать адрес входа") }
        return EpguBegin(url: url, state: ["dev": dev, "ent": ent, "sec": sec, "tm": tm, "st": st, "ver": ver])
    }

    /// Обмен fat_code на токены и первичная настройка.
    static func login(_ b: EpguBegin, callback: URL) async throws -> Session {
        var q: [String: String] = [:]
        if let comps = URLComponents(url: callback, resolvingAgainstBaseURL: false) {
            for item in comps.queryItems ?? [] { q[item.name] = item.value ?? "" }
        }
        if let err = q["error"], !err.isEmpty {
            let d = q["error_description"] ?? ""
            throw ApiError.bad("ЕСИА отказала во входе: " + err + (d.isEmpty ? "" : " (" + d + ")"))
        }
        var code = q["fat_code"] ?? ""
        if code.isEmpty { code = q["code"] ?? "" }
        if code.isEmpty { throw ApiError.bad("В ответе Госуслуг нет кода входа (fat_code)") }
        let st = (q["state"] ?? "").isEmpty ? (b.state["st"] ?? "") : (q["state"] ?? "")
        var f = "client_id=PGU&client_secret=" + urlEnc(b.state["sec"] ?? "")
        f += "&scope=" + urlEnc(scope)
        f += "&state=" + urlEnc(st)
        f += "&timestamp=" + urlEnc(b.state["tm"] ?? "")
        f += "&instanceId=" + urlEnc(b.state["ent"] ?? "")
        f += "&redirect_uri=" + urlEnc("https://www.gosuslugi.ru/tut-nichego-net")
        f += "&fat_code=" + urlEnc(code)
        f += "&grant_type=fat_code&token_type=Bearer&terminal_name=" + urlEnc(model)
        f += "&terminal_type=Android&code_verifier=" + urlEnc(b.state["ver"] ?? "")
        let r = try await EpguHttp.send("POST", "https://esia.gosuslugi.ru/aas/oauth2/te", body: f,
                                        contentType: "application/x-www-form-urlencoded")
        let api = EpguApi(ep: ["dev": b.state["dev"] ?? "", "ent": b.state["ent"] ?? "",
                               "sec": b.state["sec"] ?? "", "tm": b.state["tm"] ?? "", "st": st])
        try await api.saveTokens(epguObj(r.body), code: r.code)
        return try await api.profile()
    }

    func saveTokens(_ resp: JSON, code: Int) async throws {
        let access = resp.str("access_token")
        if access.isEmpty {
            let d = resp.str("error_description")
            throw ApiError.bad("ЕСИА не вернула токен доступа (HTTP \(code))" + (d.isEmpty ? "" : ": " + d))
        }
        var refresh = resp.str("refresh_token")
        if refresh.isEmpty { refresh = ep["rt"] ?? "" }
        var uid = resp.str("oid")
        if uid.isEmpty, let p = jwtPayload(access) {
            let sub = p.str("sub")
            uid = p.str("urn:esia:sbj_id")
            if uid.isEmpty { uid = sub }
        }
        let expires = resp.int64("expires_in") == 0 ? 3600 : resp.int64("expires_in")
        let dev = ep["dev"] ?? ""
        let ent = ep["ent"] ?? ""
        let body: JSON = [
            "id": dev, "userId": uid, "name": EpguApi.model, "expires": expires,
            "accessToken": access, "type": "Android", "refreshToken": refresh, "entToken": ent
        ]
        let data = try JSONSerialization.data(withJSONObject: body)
        let r = try await EpguHttp.send("POST", "https://www.gosuslugi.ru/auth-provider/mobile/saveToken",
                                        body: String(data: data, encoding: .utf8) ?? "{}",
                                        contentType: "application/json")
        let o = epguObj(r.body)
        let sid = o.str("sessionId")
        if sid.isEmpty { throw ApiError.bad("Госуслуги не создали сессию (saveToken без sessionId, HTTP \(r.code))") }
        ep["u"] = uid
        ep["sp"] = sid
        let acc = o.str("accessToken")
        ep["acc"] = acc.isEmpty ? access : acc
        ep["rt"] = refresh
    }

    // MARK: - транспорт

    func raw(_ method: String, _ path: String, _ body: String?) async throws -> EpguResp {
        let cookie = "u=" + (ep["u"] ?? "") + "; sp_session=" + (ep["sp"] ?? "") + "; acc_t=" + (ep["acc"] ?? "")
        let r = try await EpguHttp.send(method, "https://www.gosuslugi.ru/" + path, body: body,
                                        contentType: body == nil ? nil : "application/json", cookie: cookie)
        if let v = r.cookies["sp_session"], !v.isEmpty { ep["sp"] = v }
        if let v = r.cookies["acc_t"], !v.isEmpty { ep["acc"] = v }
        return r
    }

    func rawAuthed(_ method: String, _ path: String, _ body: String?) async throws -> EpguResp {
        let r = try await raw(method, path, body)
        if r.code == 401 || r.code == 403 || r.code == 419 || r.code == 440 {
            if try await refresh() { return try await raw(method, path, body) }
        }
        return r
    }

    func call(_ method: String, _ path: String, _ body: String? = nil) async throws -> Any {
        let r = try await rawAuthed(method, path, body)
        if r.code >= 400 { throw ApiError.http(r.code, String(r.body.prefix(300))) }
        return try Http.parse(Data(r.body.utf8))
    }

    func refresh() async throws -> Bool {
        let cs: JSON = ["userId": ep["u"] ?? "", "accessToken": ep["acc"] ?? "", "entToken": ep["ent"] ?? "",
                        "id": ep["dev"] ?? "", "name": EpguApi.model, "type": "Android"]
        if let data = try? JSONSerialization.data(withJSONObject: cs),
           let r = try? await EpguHttp.send("POST", "https://www.gosuslugi.ru/auth-provider/mobile/v2/createSession",
                                            body: String(data: data, encoding: .utf8) ?? "{}",
                                            contentType: "application/json") {
            let o = epguObj(r.body)
            let sid = o.str("sessionId")
            if !sid.isEmpty {
                ep["sp"] = sid
                let acc = o.str("accessToken")
                if !acc.isEmpty { ep["acc"] = acc }
                return true
            }
        }
        let rt = ep["rt"] ?? ""
        if rt.isEmpty { return false }
        var f = "client_id=PGU&client_secret=" + urlEnc(ep["sec"] ?? "")
        f += "&scope=" + urlEnc(EpguApi.scope)
        f += "&state=" + urlEnc(ep["st"] ?? "")
        f += "&timestamp=" + urlEnc(ep["tm"] ?? "")
        f += "&instanceId=" + urlEnc(ep["ent"] ?? "")
        f += "&redirect_uri=" + urlEnc("https://www.gosuslugi.ru/tut-nichego-net")
        f += "&grant_type=refresh_token&refresh_token=" + urlEnc(rt) + "&token_type=Bearer"
        let r = try await EpguHttp.send("POST", "https://esia.gosuslugi.ru/aas/oauth2/te", body: f,
                                        contentType: "application/x-www-form-urlencoded")
        try await saveTokens(epguObj(r.body), code: r.code)
        return true
    }

    // MARK: - профиль

    func welcome(_ sid: String, _ region: String) async {
        if region.isEmpty { return }
        let o: JSON = ["student_id": sid, "region": region, "student_type": "school"]
        guard let d = try? JSONSerialization.data(withJSONObject: o),
              let body = String(data: d, encoding: .utf8) else { return }
        for _ in 0..<8 {
            guard let r = try? await rawAuthed("POST", "api/myschool/v1/datamart/welcome", body) else { return }
            if r.code != 202 { return }
            try? await Task.sleep(nanoseconds: 2_500_000_000)
        }
    }

    func profile() async throws -> Session {
        var student: JSON?
        var role = "STUDENT"
        var lastError: Error?
        for r in ["STUDENT", "PARENT"] {
            do {
                let root = try await call("GET", "api/myschool/v2/auth/student?role=" + r)
                let list = jsonList(root, ["students"])
                if let f = list.first {
                    student = f
                    role = r
                    break
                }
            } catch let e as ApiError {
                lastError = e
                if case .http = e { continue }
                throw e
            }
        }
        guard let st = student else {
            if let e = lastError as? ApiError, case .http(let c, let body) = e {
                let d = epguObj(body).str("error_description")
                if c == 403 && d.contains("уровень") {
                    throw ApiError.bad("«Моя школа» не пускает с этой учётной записью Госуслуг: нужна подтверждённая (не упрощённая). Подтверди её через МФЦ, банк или Почту России и войди снова.")
                }
                if c == 401 || c == 403 { throw e }
                throw ApiError.bad("На Госуслугах не найден ученик" + (d.isEmpty ? "" : " («" + d + "»)") + ". Войди тем аккаунтом, к которому в «Моей школе» привязан ученик (или родителем ребёнка), и проверь, что школа подключена.")
            }
            if let e = lastError { throw e }
            throw ApiError.bad("На Госуслугах не найден профиль ученика (role=STUDENT/PARENT). Проверь, что школа подключена к «Моей школе»")
        }
        let sid = st.str("student_id")
        if st["permission_mark"] != nil && !st.bool("permission_mark") {
            let o: JSON = ["student_id": sid, "prn_mark": true]
            if let d = try? JSONSerialization.data(withJSONObject: o) {
                _ = try? await rawAuthed("POST", "api/myschool/v1/auth/prn", String(data: d, encoding: .utf8) ?? "{}")
            }
        }
        ep["region"] = st.str("student_region")
        await welcome(sid, st.str("student_region"))
        var name = (st.str("student_first_name") + " " + st.str("student_last_name")).trimmingCharacters(in: .whitespaces)
        if name.isEmpty { name = "Ученик" }

        let now = Date()
        let comps = D.cal.dateComponents([.year, .month], from: now)
        var year = (comps.month ?? 1) >= 9 ? (comps.year ?? 2025) : (comps.year ?? 2025) - 1
        if let cy = try? await call("GET", "api/myschool/v1/current_year"), let co = cy as? JSON {
            let y = co.int("current_year")
            if y > 2000 { year = y }
        }

        var className = ""
        if let map = try? await datamart(sid, [("student_classes", String(year))]),
           let last = map["student_classes"]?.last {
            let c = (last.str("class_num") + last.str("class_letter")).trimmingCharacters(in: .whitespaces)
            if !c.isEmpty { className = c + " класс" }
        }

        ep["sid"] = sid
        ep["year"] = String(year)
        ep["role"] = role
        var s = Session(token: "", refresh: nil, profileId: 0, studentId: 0, personGuid: "",
                        name: name, className: className, school: "")
        s.kind = "epgu"
        s.ep = ep
        return s
    }

    // MARK: - datamart

    func datamart(_ sid: String, _ reqs: [(String, String)]) async throws -> [String: [JSON]] {
        let first = try await datamartOnce(sid, reqs)
        if first.allError {
            await welcome(sid, ep["region"] ?? "")
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            let second = try await datamartOnce(sid, reqs)
            return second.map
        }
        return first.map
    }

    func datamartOnce(_ sid: String, _ reqs: [(String, String)]) async throws -> (map: [String: [JSON]], allError: Bool) {
        if sid.isEmpty { throw ApiError.bad("Нет идентификатора ученика — выйди и войди снова") }
        var order: [String: [String]] = [:]
        var rows: [String: [String: JSON]] = [:]
        var total = 0
        var errors = 0
        var i = 0
        while i < reqs.count {
            let chunk = Array(reqs[i..<min(reqs.count, i + 25)])
            i += 25
            let arr: [[String: Any]] = chunk.map {
                ["obj_type": $0.0, "student_id": sid, "interval_id": $0.1, "hash": NSNull()]
            }
            let data = try JSONSerialization.data(withJSONObject: arr)
            let body = String(data: data, encoding: .utf8) ?? "[]"
            var resp: EpguResp?
            for _ in 0..<12 {
                let r = try await rawAuthed("POST", "api/myschool/v1/datamart", body)
                resp = r
                if r.code != 202 { break }
                try await Task.sleep(nanoseconds: 2_500_000_000)
            }
            guard let r = resp else { continue }
            if r.code == 202 { throw ApiError.bad("«Моя школа» долго готовит данные (HTTP 202) — обнови через минуту") }
            if r.code < 200 || r.code >= 300 { throw ApiError.http(r.code, String(r.body.prefix(300))) }
            let root = try Http.parse(Data(r.body.utf8))
            for item in jsonList(root, ["data"]) {
                total += 1
                let t = item.str("obj_type")
                if item.str("data_status").lowercased() == "error" { errors += 1 }
                guard let list = item["data"] as? [Any] else { continue }
                var idx = 0
                for any in list {
                    idx += 1
                    guard let row = any as? JSON else { continue }
                    var key = row.str("marks_id")
                    if key.isEmpty && !t.contains("marks") { key = row.str("object_id") }
                    if key.isEmpty && t.contains("lessons") { key = row.str("lesson_id") }
                    if key.isEmpty { key = row.str("homeworks_id") }
                    if key.isEmpty { key = "#\(rows[t]?.count ?? 0)_\(i)_\(idx)" }
                    if row.str("obj_action").lowercased() == "delete" {
                        rows[t]?[key] = nil
                    } else {
                        if rows[t] == nil { rows[t] = [:]; order[t] = [] }
                        if rows[t]?[key] == nil { order[t]?.append(key) }
                        rows[t]?[key] = row
                    }
                }
            }
        }
        let allError = total > 0 && errors == total
        var out: [String: [JSON]] = [:]
        for (t, keys) in order {
            out[t] = keys.compactMap { rows[t]?[$0] }
        }
        return (out, allError)
    }

    static func weekIds(from: Date, to: Date) -> [String] {
        var out: [String] = []
        var seen = Set<String>()
        let c = D.cal
        var d = from
        var guardCount = 0
        while d <= to && guardCount < 800 {
            let w = c.component(.weekOfYear, from: d)
            let y = c.component(.yearForWeekOfYear, from: d)
            let s = String(format: "%02d", w) + String(y)
            if seen.insert(s).inserted { out.append(s) }
            d = D.add(d, days: 1)
            guardCount += 1
        }
        return out
    }

    static func dateOf(_ s: String) -> String {
        let t = s.replacingOccurrences(of: " ", with: "T")
        if t.count < 10 { return "" }
        let d = String(t.prefix(10))
        return D.date(d) != nil ? d : ""
    }

    static func hhmm(_ s: String) -> String {
        let t = s.replacingOccurrences(of: " ", with: "T")
        guard let i = t.firstIndex(of: "T") else { return "" }
        return String(t[t.index(after: i)...].prefix(5))
    }

    // MARK: - данные

    /// Обновить сессию Госуслуг перед синхронизацией, чтобы не ловить «сессия истекла».
    func warmUp() async {
        _ = try? await refresh()
    }

    var sid: String { ep["sid"] ?? "" }

    func schedule(from: Date, to: Date) async throws -> [Lesson] {
        let reqs = EpguApi.weekIds(from: from, to: to).map { ("student_lessons", $0) }
        let map = try await datamart(sid, reqs)
        let a = D.str(from)
        let b = D.str(to)
        var out: [Lesson] = []
        for r in map["student_lessons"] ?? [] {
            let date = EpguApi.dateOf(r.str("start_datetime").isEmpty ? r.str("date") : r.str("start_datetime"))
            if date.isEmpty || date < a || date > b { continue }
            var subject = r.str("subject_name")
            if subject.isEmpty { subject = "Урок" }
            var room = r.str("room")
            if r.bool("is_distant") { room += room.isEmpty ? "дистанционно" : " · дистанционно" }
            let teacher = [r.str("lastname"), r.str("firstname"), r.str("patronymic")]
                .filter { !$0.isEmpty }.joined(separator: " ")
            var lid = r.str("lesson_id")
            if lid.isEmpty { lid = date + r.str("start_datetime") + subject }
            let active = (r["active"] as? Bool) ?? true
            out.append(Lesson(id: "ep_" + lid, date: date,
                              start: EpguApi.hhmm(r.str("start_datetime")),
                              end: EpguApi.hhmm(r.str("end_datetime")),
                              subject: subject, room: room, teacher: teacher,
                              cancelled: !active, custom: false, edited: false))
        }
        return out
    }

    func homework(from rawFrom: Date, to rawTo: Date) async throws -> [Homework] {
        let from = D.add(rawFrom, days: -30)
        let to = D.add(rawTo, days: 60)
        let reqs = EpguApi.weekIds(from: from, to: to).map { ("student_homeworks_materials", $0) }
        let map = try await datamart(sid, reqs)
        let a = D.str(from)
        let b = D.str(to)
        var out: [Homework] = []
        var seen = Set<String>()
        for r in map["student_homeworks_materials"] ?? [] {
            var due = EpguApi.dateOf(r.str("plan_ready_date"))
            if due.isEmpty { due = EpguApi.dateOf(r.str("create_datetime")) }
            if due.isEmpty || due < a || due > b { continue }
            var subject = r.str("subject_name")
            if subject.isEmpty { subject = "Предмет" }
            var text = r.str("description")
            var links: [String] = []
            for m in r.arr("materials") {
                var url = m.str("url")
                if url.isEmpty { url = m.str("link") }
                if url.isEmpty { continue }
                var title = m.str("title")
                if title.isEmpty { title = m.str("name") }
                links.append(title.isEmpty ? url : title + ": " + url)
            }
            if let ac = r.obj("additional_content") {
                let url = ac.str("material_url")
                if !url.isEmpty {
                    let n = ac.str("material_name")
                    links.append(n.isEmpty ? url : n + ": " + url)
                }
            }
            if !links.isEmpty { text += (text.isEmpty ? "" : "\n") + links.joined(separator: "\n") }
            if text.isEmpty { text = "Без описания" }
            var hid = r.str("homeworks_id")
            if hid.isEmpty { hid = r.str("ready_lesson_id") + "_" + subject }
            let id = "ep_" + hid
            if !seen.insert(id).inserted { continue }
            out.append(Homework(id: id, subject: subject, text: text, due: due, done: false, custom: false, edited: false))
        }
        return out
    }

    func marks() async throws -> [Mark] {
        let now = Date()
        let c = D.cal
        let m = c.component(.month, from: now)
        let y = m >= 9 ? c.component(.year, from: now) : c.component(.year, from: now) - 1
        let year = Int(ep["year"] ?? "") ?? y
        var comps = DateComponents()
        comps.year = year
        comps.month = 9
        comps.day = 1
        let start = c.date(from: comps) ?? D.add(now, days: -200)
        let reqs = EpguApi.weekIds(from: start, to: now).map { ("student_marks", $0) }
        let map = try await datamart(sid, reqs)
        var out: [Mark] = []
        var seen = Set<String>()
        var n = 0
        for r in map["student_marks"] ?? [] {
            n += 1
            let value = EpguApi.markValue(r, sid)
            if value.isEmpty { continue }
            var subject = r.str("subject_name")
            if subject.isEmpty { subject = "Предмет" }
            var date = EpguApi.dateOf(r.str("mark_date"))
            if date.isEmpty { date = D.str(now) }
            var w = 1
            let ws = r.str("weight").replacingOccurrences(of: ",", with: ".")
            if let dv = Double(ws) { w = max(1, Int(dv.rounded())) }
            var note = r.str("work_name")
            let kind = r.str("work_kind")
            if !kind.isEmpty { note += (note.isEmpty ? "" : " · ") + kind }
            let comment = r.str("comment")
            if !comment.isEmpty { note += (note.isEmpty ? "" : " · ") + comment }
            var mid = r.str("marks_id")
            if mid.isEmpty { mid = r.str("object_id") }
            if mid.isEmpty { mid = date + subject + value + String(n) }
            let id = "ep_" + mid
            if !seen.insert(id).inserted { continue }
            out.append(Mark(id: id, subject: subject, value: value, weight: w, date: date, note: note, custom: false, edited: false))
        }
        return out
    }

    static func markValue(_ r: JSON, _ sid: String) -> String {
        var v = r.str("mark_value1")
        if v.isEmpty, let tests = r["students_test"] as? [Any] {
            for t in tests {
                guard let o = t as? JSON else { continue }
                if o.str("student_id") == sid || v.isEmpty {
                    v = o.str("mark_value1")
                }
            }
        }
        if v.isEmpty { v = r.str("mark_value2") }
        return v
    }
}

// MARK: - экран входа

struct EpguLoginView: View {
    var onDone: (EpguBegin, URL) -> Void
    var onCancel: () -> Void
    @State private var begin: EpguBegin?
    @State private var failure = ""

    var body: some View {
        NavigationView {
            ZStack {
                VoidBackground()
                if let b = begin {
                    EpguWeb(begin: b, onCallback: { url in onDone(b, url) })
                        .ignoresSafeArea(edges: .bottom)
                } else if !failure.isEmpty {
                    VStack(spacing: 14) {
                        Text(failure)
                            .font(.system(size: 14))
                            .foregroundColor(Theme.text)
                            .multilineTextAlignment(.center)
                        Button("Повторить") { load() }
                    }
                    .padding(24)
                } else {
                    VStack(spacing: 12) {
                        ProgressView()
                        Text("Готовлю вход через Госуслуги…")
                            .font(.system(size: 14))
                            .foregroundColor(Theme.dim)
                    }
                }
            }
            .navigationTitle("Моя школа")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Закрыть", action: onCancel) }
            }
        }
        .navigationViewStyle(.stack)
        .onAppear { if begin == nil { load() } }
    }

    func load() {
        failure = ""
        Task {
            do {
                begin = try await EpguApi.begin()
            } catch {
                failure = error.localizedDescription
            }
        }
    }
}

struct EpguWeb: UIViewRepresentable {
    let begin: EpguBegin
    var onCallback: (URL) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> WKWebView {
        let cfg = WKWebViewConfiguration()
        cfg.websiteDataStore = WKWebsiteDataStore.nonPersistent()
        let w = WKWebView(frame: .zero, configuration: cfg)
        w.navigationDelegate = context.coordinator
        w.load(URLRequest(url: begin.url))
        return w
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {
        context.coordinator.parent = self
    }

    final class Coordinator: NSObject, WKNavigationDelegate {
        var parent: EpguWeb
        var done = false

        init(_ p: EpguWeb) { parent = p }

        func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                     decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            if let u = navigationAction.request.url, u.scheme == "gosuslugi-school" {
                decisionHandler(.cancel)
                if !done {
                    done = true
                    DispatchQueue.main.async { self.parent.onCallback(u) }
                }
                return
            }
            decisionHandler(.allow)
        }
    }
}
