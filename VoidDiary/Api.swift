import Foundation

enum ApiError: LocalizedError {
    case http(Int, String)
    case bad(String)
    case expired

    var errorDescription: String? {
        switch self {
        case .http(let code, _):
            if code == 401 || code == 403 { return "доступ запрещён, сессия истекла" }
            if code == 404 { return "метод не найден — сервер мог измениться" }
            if code == 429 { return "слишком много запросов, попробуй позже" }
            if code >= 500 { return "сервер «Моей школы» временно не отвечает" }
            return "сервер вернул ошибку \(code)"
        case .bad(let s): return s
        case .expired: return "сессия истекла, войди заново"
        }
    }
}

struct TokenPair {
    var token: String
    var refresh: String?
}

final class MshApi {
    var session: Session
    var onSessionUpdate: ((Session) -> Void)?

    static let userAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1"

    init(session: Session) {
        self.session = session
    }

    // MARK: - transport

    static func raw(_ method: String, _ url: String, headers: [String: String], body: String? = nil) async throws -> Data {
        guard let u = URL(string: url) else { throw ApiError.bad("плохой адрес") }
        var req = URLRequest(url: u)
        req.httpMethod = method
        req.timeoutInterval = 25
        for (k, v) in headers { req.setValue(v, forHTTPHeaderField: k) }
        if let b = body {
            req.httpBody = b.data(using: .utf8)
            req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        }
        let (data, resp) = try await URLSession.shared.data(for: req)
        if let h = resp as? HTTPURLResponse, h.statusCode >= 400 {
            throw ApiError.http(h.statusCode, String(data: data.prefix(300), encoding: .utf8) ?? "")
        }
        return data
    }

    static func baseHeaders(_ token: String?) -> [String: String] {
        var h = ["Accept": "application/json, text/plain, */*", "User-Agent": userAgent]
        if let t = token { h["Authorization"] = "Bearer " + t }
        return h
    }

    func webHeaders(_ profileId: Int64) -> [String: String] {
        var h = MshApi.baseHeaders(session.token)
        h["Auth-Token"] = session.token
        h["X-mes-subsystem"] = "familyweb"
        h["Profile-Type"] = "student"
        if profileId > 0 { h["Profile-Id"] = String(profileId) }
        return h
    }

    func mobileHeaders(_ profileId: Int64) -> [String: String] {
        var h = MshApi.baseHeaders(session.token)
        h["x-mes-subsystem"] = "familymp"
        h["client-type"] = "diary-mobile"
        h["Accept-Language"] = "ru"
        if profileId > 0 { h["Profile-Id"] = String(profileId) }
        h["X-Mes-RoleId"] = "1"
        return h
    }

    func get(_ path: String, headers: [String: String]) async throws -> Any {
        do {
            let d = try await MshApi.raw("GET", session.region.api + path, headers: headers)
            return try MshApi.parse(d)
        } catch ApiError.http(let code, _) where code == 401 {
            if try await refreshToken() {
                var h = headers
                h["Authorization"] = "Bearer " + session.token
                if h["Auth-Token"] != nil { h["Auth-Token"] = session.token }
                let d = try await MshApi.raw("GET", session.region.api + path, headers: h)
                return try MshApi.parse(d)
            }
            throw ApiError.expired
        }
    }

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

    // MARK: - tokens

    static func pickToken(_ o: JSON) -> String? {
        for k in ["mesh_access_token", "token", "access_token", "auth_token"] {
            let s = o.str(k)
            if !s.isEmpty { return s }
        }
        return nil
    }

    static func pickRefresh(_ o: JSON) -> String? {
        for k in ["mesh_refresh_token", "refresh_token", "refreshToken"] {
            let s = o.str(k)
            if !s.isEmpty { return s }
        }
        return nil
    }

    static func exchangeCode(region: Region, code: String, state: String?) async throws -> TokenPair {
        var path = "/v3/auth/token?code=" + urlEnc(code)
        if let s = state, !s.isEmpty { path += "&state=" + urlEnc(s) }
        let d = try await raw("GET", region.api + path, headers: baseHeaders(nil))
        let res = try parse(d)
        var o = (res as? JSON) ?? [:]
        if let inner = o.obj("user_authentication_for_mobile_response") { o = inner }
        guard let t = pickToken(o) else { throw ApiError.bad("сервер не выдал токен") }
        return TokenPair(token: t, refresh: pickRefresh(o))
    }

    func refreshToken() async throws -> Bool {
        guard let r = session.refresh, !r.isEmpty else { return false }
        do {
            let d = try await MshApi.raw("POST", session.region.api + "/v3/token/refresh",
                                         headers: MshApi.baseHeaders(nil), body: "refresh_token=" + urlEnc(r))
            var o: JSON = [:]
            if let res = try? MshApi.parse(d), let j = res as? JSON {
                o = j.obj("user_authentication_for_mobile_response") ?? j
            } else if let s = String(data: d, encoding: .utf8) {
                o = ["token": s.replacingOccurrences(of: "\"", with: "").trimmingCharacters(in: .whitespacesAndNewlines)]
            }
            guard let t = MshApi.pickToken(o), t.split(separator: ".").count >= 3 else { return false }
            session.token = t
            if let nr = MshApi.pickRefresh(o) { session.refresh = nr }
            onSessionUpdate?(session)
            return true
        } catch {
            return false
        }
    }

    // MARK: - profile

    static func bootstrap(region: Region, token: String, refresh: String?, profileHint: Int64) async throws -> Session {
        var s = Session(region: region, token: token, refresh: refresh, profileId: 0, studentId: 0,
                        personGuid: "", name: "", className: "", school: "")
        let api = MshApi(session: s)
        var pid = profileHint
        if let claims = jwtPayload(token) {
            let prf = claims.int64("prf")
            if prf > 0 { pid = prf }
        }
        // профиль ученика из ACL
        var studentProfile: JSON? = nil
        if let res = try? await api.get("/api/ej/acl/v1/mod-acl/users/profile_info", headers: api.webHeaders(pid)) {
            let list = jsonList(res, ["profiles"])
            for p in list where p.str("type") == "student" {
                studentProfile = p
                let id = p.int64("id")
                if id > 0 { pid = id }
                break
            }
        }
        var child: JSON? = nil
        var prof: JSON? = nil
        if let res = try? await api.get("/api/family/mobile/v1/profile", headers: api.mobileHeaders(pid)),
           let o = res as? JSON {
            child = o.arr("children").first
            prof = o.obj("profile")
        }
        if child == nil && prof == nil {
            let res = try await api.get("/api/family/web/v1/profile", headers: api.webHeaders(pid))
            if let o = res as? JSON {
                child = o.arr("children").first
                prof = o.obj("profile")
            }
        }
        guard let who = child ?? prof else {
            throw ApiError.bad("не удалось найти профиль ученика — проверь, что вход выполнен учеником")
        }
        s.studentId = who.int64("id")
        s.profileId = pid > 0 ? pid : (prof?.int64("id") ?? 0)
        let first = who.str("first_name")
        let last = who.str("last_name")
        s.name = (first + " " + last).trimmingCharacters(in: .whitespaces)
        s.className = who.str("class_name")
        if let sc = who.obj("school") {
            let short = sc.str("short_name")
            s.school = short.isEmpty ? sc.str("name") : short
        }
        var guid = who.str("contingent_guid")
        if guid.isEmpty, let sp = studentProfile {
            for k in ["msh", "person_id", "contingent_guid", "person_guid"] {
                let v = sp.str(k)
                if v.count >= 30 { guid = v; break }
            }
        }
        s.personGuid = guid
        return s
    }

    // MARK: - data

    func schedule(from: Date, to: Date) async throws -> [Lesson] {
        var out: [Lesson] = []
        if !session.personGuid.isEmpty {
            var path = "/api/eventcalendar/v1/api/events?person_ids=" + urlEnc(session.personGuid)
            path += "&begin_date=" + D.str(from) + "&end_date=" + D.str(to)
            path += "&expand=" + urlEnc("homework,marks")
            path += "&source_types=" + urlEnc("PLAN,AE,EC,EVENTS,AFISHA,ORGANIZER,OLYMPIAD,PROF")
            var h = webHeaders(session.profileId)
            h["x-mes-role"] = "student"
            h["Cookie"] = "auth_token=" + session.token + "; student_id=" + String(session.studentId)
            if let res = try? await get(path, headers: h) {
                out = MshApi.lessons(fromEvents: jsonList(res, ["response"]))
            }
        }
        if out.isEmpty {
            // запасной путь: расписание по дням
            var day = from
            var n = 0
            while day <= to && n < 16 {
                let path = "/api/family/web/v1/schedule?student_id=\(session.studentId)&date=" + D.str(day)
                if let res = try? await get(path, headers: webHeaders(session.profileId)), let o = res as? JSON {
                    out.append(contentsOf: MshApi.lessons(fromActivities: o.arr("activities"), date: D.str(day)))
                }
                day = D.add(day, days: 1)
                n += 1
            }
        }
        return out.sorted { ($0.date, $0.start) < ($1.date, $1.start) }
    }

    static func lessons(fromEvents list: [JSON]) -> [Lesson] {
        var out: [Lesson] = []
        for e in list {
            let source = e.str("source")
            if !source.isEmpty && source != "PLAN" && source != "AE" && source != "EC" { continue }
            let startAt = e.str("start_at")
            guard startAt.count >= 16 else { continue }
            let date = String(startAt.prefix(10))
            let start = String(startAt.dropFirst(11).prefix(5))
            let finish = e.str("finish_at")
            let end = finish.count >= 16 ? String(finish.dropFirst(11).prefix(5)) : start
            var subject = e.str("subject_name")
            if subject.isEmpty { subject = e.str("title") }
            if subject.isEmpty { subject = "Событие" }
            var room = e.str("room_number")
            if room.isEmpty { room = e.str("room_name") }
            let l = Lesson(id: "L|\(date)|\(start)|\(subject)", date: date, start: start, end: end,
                           subject: subject, room: room, teacher: teacherName(e.obj("teacher")),
                           cancelled: e.bool("cancelled"), custom: false, edited: false)
            out.append(l)
        }
        return out
    }

    static func lessons(fromActivities list: [JSON], date: String) -> [Lesson] {
        var out: [Lesson] = []
        for a in list {
            let lesson = a.obj("lesson") ?? a
            var start = a.str("begin_time")
            if start.isEmpty { start = lesson.str("begin_time") }
            var end = a.str("end_time")
            if end.isEmpty { end = lesson.str("end_time") }
            start = String(start.prefix(5))
            end = String(end.prefix(5))
            var subject = lesson.str("subject_name")
            if subject.isEmpty { subject = a.str("subject_name") }
            if subject.isEmpty { subject = "Урок" }
            var room = a.str("room_number")
            if room.isEmpty { room = lesson.str("room_number") }
            out.append(Lesson(id: "L|\(date)|\(start)|\(subject)", date: date, start: start, end: end,
                              subject: subject, room: room, teacher: teacherName(lesson.obj("teacher")),
                              cancelled: a.str("is_cancelled") == "Y" || lesson.str("is_cancelled") == "Y",
                              custom: false, edited: false))
        }
        return out
    }

    func homework(from: Date, to: Date) async throws -> [Homework] {
        let path = "/api/family/web/v1/homeworks?from=\(D.str(from))&to=\(D.str(to))&student_id=\(session.studentId)"
        let res = try await get(path, headers: webHeaders(session.profileId))
        var out: [Homework] = []
        for h in jsonList(res, ["payload"]) {
            var text = h.str("description")
            if text.isEmpty { text = h.str("homework") }
            if text.isEmpty { continue }
            var subject = h.str("subject_name")
            if subject.isEmpty { subject = "Предмет" }
            let due = String(h.str("date").prefix(10))
            var rid = h.int64("homework_entry_id")
            if rid == 0 { rid = h.int64("homework_id") }
            let id = rid != 0 ? "H|\(rid)" : "H|\(due)|\(subject)|\(text.prefix(24))"
            out.append(Homework(id: id, subject: subject, text: text, due: due,
                                done: h.bool("is_done"), custom: false, edited: false))
        }
        return out
    }

    func marks() async throws -> [Mark] {
        let path = "/api/family/web/v1/subject_marks?student_id=\(session.studentId)"
        let res = try await get(path, headers: webHeaders(session.profileId))
        var out: [Mark] = []
        var seen: [String: Int] = [:]
        for s in jsonList(res, ["payload"]) {
            var subject = s.str("subject_name")
            if subject.isEmpty { subject = "Предмет" }
            for p in s.arr("periods") {
                for m in p.arr("marks") {
                    let value = m.str("value")
                    if value.isEmpty { continue }
                    let date = String(m.str("date").prefix(10))
                    let base = "M|\(subject)|\(date)|\(value)|\(m.str("control_form_name"))"
                    let k = (seen[base] ?? 0) + 1
                    seen[base] = k
                    var note = m.str("control_form_name")
                    let c = m.str("comment")
                    if !c.isEmpty { note += (note.isEmpty ? "" : " · ") + c }
                    out.append(Mark(id: base + "|\(k)", subject: subject, value: value,
                                    weight: max(1, m.int("weight", 1)), date: date, note: note,
                                    custom: false, edited: false))
                }
            }
        }
        return out
    }
}
