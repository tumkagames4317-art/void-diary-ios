import Foundation
import SwiftUI
import WebKit

enum NetSchool {
    /// Регионы из каталога адресов: название, адрес, примечание.
    static let regions: [(name: String, url: String, note: String)] = [
        ("Алтайский край", "https://netschool.edu22.info", ""),
        ("Амурская область", "https://region.obramur.ru", ""),
        ("Волгоградская область", "https://sgo.volganet.ru", ""),
        ("Забайкальский край", "https://region.zabedu.ru", ""),
        ("Калужская область", "https://edu.admoblkaluga.ru:444", ""),
        ("Камчатский край", "https://school.sgo41.ru", ""),
        ("Костромская область", "https://netschool.eduportal44.ru", ""),
        ("Краснодарский край", "https://sgo.rso23.ru", ""),
        ("Ленинградская область", "https://e-school.obr.lenreg.ru", ""),
        ("Московская область (Черноголовка)", "https://journal.nschg.ru", "Только Черноголовка, не вся область"),
        ("Приморский край", "https://sgo.prim-edu.ru", ""),
        ("Республика Бурятия", "https://deti.obr03.ru", ""),
        ("Республика Коми", "https://giseo.rkomi.ru", ""),
        ("Республика Марий Эл", "https://sgo.mari-el.gov.ru", "Логин-пароль и Госуслуги"),
        ("Республика Мордовия", "https://sgo.e-mordovia.ru", ""),
        ("Республика Саха (Якутия)", "https://sgo.e-yakutia.ru", "Вероятно, только через Госуслуги"),
        ("Самарская область", "https://asurso.ru", "АСУ РСО, родственная система"),
        ("Сахалинская область", "https://netcity.admsakhalin.ru:11111", "Госуслуги; пароль школы — для младше 14"),
        ("Тверская область", "https://sgo.tvobr.ru", ""),
        ("Томская область", "https://sgo.tomedu.ru", "Госуслуги"),
        ("Тульская область", "https://sgo.edu71.ru", ""),
        ("Ульяновская область", "https://sgo.cit73.ru", "Госуслуги"),
        ("Чувашская Республика", "https://net-school.cap.ru", "Госуслуги"),
        ("Ямало-Ненецкий АО", "https://sgo.yanao.ru", ""),
    ]

    /// «sgo.edu-74.ru», «https://…/webapi/…» → «https://sgo.edu-74.ru»
    static func normalize(_ s: String) -> String {
        var t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.isEmpty { return "" }
        if !t.lowercased().hasPrefix("http") { t = "https://" + t }
        guard let u = URL(string: t), let host = u.host, !host.isEmpty,
              host.range(of: "^[\\p{L}\\p{N}.-]+$", options: .regularExpression) != nil,
              host.contains(".") || host == "localhost" else { return "" }
        let scheme = u.scheme ?? "https"
        if let p = u.port { return "\(scheme)://\(host):\(p)" }
        return "\(scheme)://\(host)"
    }

    static func alive(_ base: String) async -> Bool {
        guard let u = URL(string: base + "/webapi/logindata") else { return false }
        var req = URLRequest(url: u)
        req.timeoutInterval = 5
        req.setValue("application/json, text/plain, */*", forHTTPHeaderField: "Accept")
        guard let (data, _) = try? await URLSession.shared.data(for: req) else { return false }
        let s = (String(data: data, encoding: .utf8) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return s.hasPrefix("{") || s.hasPrefix("[")
    }

    /// Параллельно проверяет все известные серверы.
    static func detect() async -> [String] {
        let hosts = regions.map { $0.url }
        var ok = Set<String>()
        await withTaskGroup(of: (String, Bool).self) { group in
            for h in hosts {
                group.addTask { (h, await alive(h)) }
            }
            for await (h, good) in group where good { ok.insert(h) }
        }
        return hosts.filter { ok.contains($0) }
    }

    static func name(for url: String) -> String {
        regions.first { $0.url == url }?.name ?? url.replacingOccurrences(of: "https://", with: "")
    }
}

struct NetLogin {
    var base: String
    var at: String
    var cookies: String
    var studentId: String
    var yearId: String
}

// MARK: - API

final class NetApi {
    var session: Session

    init(session: Session) { self.session = session }

    var base: String { session.netBase ?? "" }

    func get(_ path: String) async throws -> Any {
        guard let u = URL(string: base + path) else { throw ApiError.bad("плохой адрес") }
        var req = URLRequest(url: u)
        req.timeoutInterval = 25
        req.setValue("application/json, text/plain, */*", forHTTPHeaderField: "Accept")
        req.setValue(Http.userAgent, forHTTPHeaderField: "User-Agent")
        req.setValue(base + "/", forHTTPHeaderField: "Referer")
        req.setValue("XMLHttpRequest", forHTTPHeaderField: "X-Requested-With")
        if let at = session.netAt, !at.isEmpty { req.setValue(at, forHTTPHeaderField: "at") }
        if let c = session.netCookies, !c.isEmpty { req.setValue(c, forHTTPHeaderField: "Cookie") }
        req.httpShouldHandleCookies = false
        let (data, resp) = try await URLSession.shared.data(for: req)
        if let h = resp as? HTTPURLResponse, h.statusCode >= 400 {
            if h.statusCode == 401 || h.statusCode == 403 { throw ApiError.expired }
            throw ApiError.http(h.statusCode, String(data: data.prefix(300), encoding: .utf8) ?? "")
        }
        return try Http.parse(data)
    }

    /// Ученик и учебный год, если вход не успел их поймать.
    func resolve() async throws {
        if (session.netStudent ?? "").isEmpty {
            let r: Any
            do {
                r = try await get("/webapi/student/diary/init")
            } catch let e as ApiError {
                if case .http(let c, _) = e, c == 404 {
                    throw ApiError.bad("На этом сайте нет интерфейса «Сетевого города» (/webapi не найден). Похоже, это другая система (например, «Электронный журнал» или Ruobr), приложение с такими не работает.")
                }
                throw e
            }
            if let o = r as? JSON {
                var sid = o.str("currentStudentId")
                if sid == "0" || sid == "-1" || sid == "null" { sid = "" }
                if sid.isEmpty, let first = o.arr("students").first { sid = first.str("studentId") }
                session.netStudent = sid
                if session.name.isEmpty, let first = o.arr("students").first {
                    session.name = first.str("nickName")
                }
            }
        }
        if (session.netStudent ?? "").isEmpty { throw ApiError.bad("сервер не сказал, какой ученик здесь твой") }
        if (session.netYear ?? "").isEmpty {
            if let r = try? await get("/webapi/years/current"), let o = r as? JSON {
                session.netYear = o.str("id")
            }
        }
    }

    struct Week {
        var lessons: [Lesson] = []
        var homework: [Homework] = []
        var marks: [Mark] = []
    }

    func week(_ monday: Date, slim: Bool) async throws -> Week {
        let sid = session.netStudent ?? ""
        var path = "/webapi/student/diary?studentId=" + urlEnc(sid)
            + "&weekStart=" + D.str(monday) + "&weekEnd=" + D.str(D.add(monday, days: 6))
        if let y = session.netYear, !y.isEmpty { path += "&yearId=" + urlEnc(y) }
        if !slim { path += "&withLaAssigns=true&withPastMandatory=true" }
        let r = try await get(path)
        var w = Week()
        guard let o = r as? JSON else { return w }
        for day in o.arr("weekDays") {
            let date = String(day.str("date").prefix(10))
            if date.count != 10 { continue }
            for l in day.arr("lessons") {
                let name = l.str("subjectName")
                if name.isEmpty { continue }
                let num = l.int("number")
                let start = String(l.str("startTime").prefix(5))
                let end = String(l.str("endTime").prefix(5))
                w.lessons.append(Lesson(id: "NL|\(date)|\(num)|\(name)", date: date, start: start, end: end,
                                        subject: name, room: l.str("room"), teacher: "",
                                        cancelled: false, custom: false, edited: false))
                for a in l.arr("assignments") {
                    var aid = a.str("id")
                    if aid.isEmpty { aid = "\(date)|\(num)|\(a.str("assignmentName"))" }
                    let title = a.str("assignmentName")
                    if let m = a.obj("mark") {
                        let val = m.str("mark")
                        let duty = m.bool("dutyMark")
                        if !val.isEmpty && val != "null" && (!duty || val.range(of: "^[1-5]", options: .regularExpression) != nil) {
                            w.marks.append(Mark(id: "NM|\(aid)", subject: name, value: val,
                                                weight: max(1, a.int("weight", 1)), date: date, note: title,
                                                custom: false, edited: false))
                        }
                    }
                    if a.int("typeId") == 3 && !title.isEmpty {
                        let due = String(a.str("dueDate").prefix(10))
                        w.homework.append(Homework(id: "NH|\(aid)", subject: name, text: title,
                                                   due: due.count == 10 ? due : date, done: false,
                                                   custom: false, edited: false))
                    }
                }
            }
        }
        return w
    }

    func fetchAll() async throws -> (lessons: [Lesson], homework: [Homework], marks: [Mark], session: Session) {
        try await resolve()
        let today = Date()
        let c = D.cal
        let year = c.component(.year, from: today)
        let month = c.component(.month, from: today)
        let sy = month >= 9 ? year : year - 1
        let sept = D.date(String(format: "%04d-09-01", sy)) ?? today
        let from = D.monday(sept)
        let thisWeek = D.monday(today)
        let to = D.add(thisWeek, days: 14)
        var mondays: [Date] = []
        var d = from
        while d <= to {
            mondays.append(d)
            d = D.add(d, days: 7)
        }
        var slim = false
        var ok = 0
        var lastError: Error?
        var results: [Week] = []
        var i = 0
        while i < mondays.count {
            let batch = Array(mondays[i..<min(i + 4, mondays.count)])
            i += 4
            let useSlim = slim
            let part: [Week?] = await withTaskGroup(of: (Int, Week?).self) { group in
                for (k, m) in batch.enumerated() {
                    group.addTask { [self] in
                        do { return (k, try await week(m, slim: useSlim)) } catch {
                            do { return (k, try await week(m, slim: true)) } catch { return (k, nil) }
                        }
                    }
                }
                var out = [Week?](repeating: nil, count: batch.count)
                for await (k, w) in group { out[k] = w }
                return out
            }
            for w in part {
                if let w = w { results.append(w); ok += 1 } else if lastError == nil { lastError = ApiError.bad("часть недель не загрузилась") }
            }
            if ok == 0 && i >= 4 { slim = true }
        }
        if ok == 0 { throw lastError ?? ApiError.bad("ни одна неделя не загрузилась") }
        var lessons: [Lesson] = []
        var hw: [Homework] = []
        var marks: [Mark] = []
        var seenMarks = Set<String>()
        for w in results {
            lessons.append(contentsOf: w.lessons)
            hw.append(contentsOf: w.homework)
            for m in w.marks where !seenMarks.contains(m.id) { seenMarks.insert(m.id); marks.append(m) }
        }
        // уроки нужны только вокруг сегодняшнего дня
        let lo = D.str(D.add(thisWeek, days: -14))
        lessons = lessons.filter { $0.date >= lo }
        return (lessons, hw, marks, session)
    }
}

// MARK: - выбор региона

struct NetRegionView: View {
    var onPick: (String) -> Void
    var onCancel: () -> Void
    @State private var query = ""
    @State private var custom = ""
    @State private var detecting = false
    @State private var found: [String] = []
    @State private var detectedOnce = false

    private var list: [(name: String, url: String, note: String)] {
        let q = query.lowercased()
        return NetSchool.regions.filter { q.isEmpty || $0.name.lowercased().contains(q) }
    }

    var body: some View {
        Nav {
            ZStack {
                VoidBackground()
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        Text("Выбери регион — откроется настоящая страница входа твоего «Сетевого города». Логин, пароль или Госуслуги вводятся на ней, приложение пароль не видит и не хранит: ему достаётся только сессия.")
                            .font(.system(size: 13.5))
                            .foregroundColor(Theme.dim)
                        if detecting {
                            HStack { ProgressView(); Text("Ищу сервер по всем известным адресам…").font(.system(size: 14)) }
                                .foregroundColor(Theme.text)
                        } else {
                            Button("Определить автоматически") { detect() }
                                .font(.system(size: 15, weight: .semibold, design: .rounded))
                        }
                        if detectedOnce && !detecting {
                            if found.isEmpty {
                                Text("Ни один известный адрес не отозвался — выбери регион вручную или впиши адрес.")
                                    .font(.system(size: 13)).foregroundColor(Theme.markColor(2))
                            } else {
                                SectionLabel("Откликнулись")
                                ForEach(found, id: \.self) { u in row(NetSchool.name(for: u), u, "") }
                            }
                        }
                        SectionLabel("Регионы")
                        TextField("Поиск по названию", text: $query)
                            .padding(12)
                            .background(RoundedRectangle(cornerRadius: 14).stroke(Theme.line, lineWidth: 1))
                            .foregroundColor(Theme.text)
                        ForEach(list, id: \.url) { r in row(r.name, r.url, r.note) }
                        SectionLabel("Свой адрес")
                        TextField("sgo.example.ru", text: $custom)
                            .textInputAutocapitalization(.never)
                            .disableAutocorrection(true)
                            .keyboardType(.URL)
                            .padding(12)
                            .background(RoundedRectangle(cornerRadius: 14).stroke(Theme.line, lineWidth: 1))
                            .foregroundColor(Theme.text)
                        PrimaryButton(title: "Открыть страницу входа") {
                            let u = NetSchool.normalize(custom)
                            if !u.isEmpty { onPick(u) }
                        }
                        .opacity(NetSchool.normalize(custom).isEmpty ? 0.4 : 1)
                    }
                    .padding(16)
                }
            }
            .navigationTitle("Сетевой город")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Закрыть", action: onCancel) }
            }
        }
    }

    func row(_ name: String, _ url: String, _ note: String) -> some View {
        Button { onPick(url) } label: {
            VStack(alignment: .leading, spacing: 3) {
                Text(name).font(.system(size: 16, weight: .semibold, design: .rounded))
                Text(url.replacingOccurrences(of: "https://", with: "") + (note.isEmpty ? "" : " · " + note))
                    .font(.system(size: 12)).foregroundColor(Theme.dim)
            }
            .foregroundColor(Theme.text)
            .frame(maxWidth: .infinity, alignment: .leading)
            .card(pad: 12)
        }
        .buttonStyle(.plain)
    }

    func detect() {
        detecting = true
        Task {
            let r = await NetSchool.detect()
            await MainActor.run {
                found = r
                detecting = false
                detectedOnce = true
            }
        }
    }
}

// MARK: - вход на сайте «Сетевого города»

struct NetLoginView: View {
    let base: String
    var onDone: (NetLogin) -> Void
    var onCancel: () -> Void
    @State private var message = "Войди на сайте — окно закроется само"
    @State private var force = 0

    var body: some View {
        Nav {
            ZStack(alignment: .bottom) {
                NetWebLogin(base: base, force: force, onDone: onDone, onMessage: { message = $0 })
                    .ignoresSafeArea(edges: .bottom)
                VStack(spacing: 8) {
                    Text(message)
                        .font(.system(size: 13, weight: .medium, design: .rounded))
                        .foregroundColor(Theme.text)
                        .padding(.horizontal, 14).padding(.vertical, 8)
                        .background(Capsule().fill(Theme.card))
                        .overlay(Capsule().stroke(Theme.line, lineWidth: 1))
                    Button { force += 1 } label: {
                        Text("Я вошёл — продолжить")
                            .font(.system(size: 14, weight: .semibold, design: .rounded))
                            .padding(.horizontal, 16).padding(.vertical, 10)
                            .background(Capsule().fill(Color.accentColor))
                            .foregroundColor(Theme.bg)
                    }
                }
                .padding(.bottom, 12)
            }
            .navigationTitle(base.replacingOccurrences(of: "https://", with: ""))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Закрыть", action: onCancel) }
            }
        }
    }
}

final class NetScriptHandler: NSObject, WKScriptMessageHandler {
    var onToken: ((String, String) -> Void)?

    func userContentController(_ c: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let d = message.body as? [String: Any], let t = d["t"] as? String else { return }
        onToken?(t.trimmingCharacters(in: .whitespacesAndNewlines), (d["u"] as? String) ?? "")
    }
}

struct NetWebLogin: UIViewRepresentable {
    let base: String
    let force: Int
    var onDone: (NetLogin) -> Void
    var onMessage: (String) -> Void

    static let hook = """
    (function(){if(window.__nsHook)return;window.__nsHook=1;
    function rep(t,u){try{window.webkit.messageHandlers.nsw.postMessage({t:String(t),u:String(u||'')});}catch(e){}}
    try{var oO=XMLHttpRequest.prototype.open;XMLHttpRequest.prototype.open=function(m,u){this.__u=u;return oO.apply(this,arguments);};
    var oS=XMLHttpRequest.prototype.setRequestHeader;XMLHttpRequest.prototype.setRequestHeader=function(k,v){if(String(k).toLowerCase()==='at')rep(v,this.__u);return oS.apply(this,arguments);};}catch(e){}
    try{var oF=window.fetch;if(oF)window.fetch=function(u,o){try{var h=o&&o.headers;var url=(typeof u==='string')?u:(u&&u.url);if(h){if(typeof h.get==='function'){var x=h.get('at');if(x)rep(x,url);}else{for(var k in h){if(String(k).toLowerCase()==='at')rep(h[k],url);}}}}catch(e){}return oF.apply(this,arguments);};}catch(e){}
    })();
    """

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> WKWebView {
        let cfg = WKWebViewConfiguration()
        cfg.websiteDataStore = WKWebsiteDataStore.default()
        let ucc = WKUserContentController()
        ucc.addUserScript(WKUserScript(source: NetWebLogin.hook, injectionTime: .atDocumentStart, forMainFrameOnly: false))
        let h = NetScriptHandler()
        h.onToken = { [weak c = context.coordinator] t, u in c?.gotToken(t, u) }
        ucc.add(h, name: "nsw")
        cfg.userContentController = ucc
        let w = WKWebView(frame: .zero, configuration: cfg)
        w.navigationDelegate = context.coordinator
        context.coordinator.web = w
        context.coordinator.handler = h
        if let u = URL(string: base + "/") { w.load(URLRequest(url: u)) }
        return w
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {
        context.coordinator.parent = self
        if force != context.coordinator.lastForce {
            context.coordinator.lastForce = force
            context.coordinator.forceFinish()
        }
    }

    static func dismantleUIView(_ uiView: WKWebView, coordinator: Coordinator) {
        uiView.configuration.userContentController.removeScriptMessageHandler(forName: "nsw")
    }

    final class Coordinator: NSObject, WKNavigationDelegate {
        var parent: NetWebLogin
        weak var web: WKWebView?
        var handler: NetScriptHandler?
        var token = ""
        var studentId = ""
        var yearId = ""
        var finished = false
        var provoked = false
        var lastForce = 0

        init(_ p: NetWebLogin) { parent = p }

        func gotToken(_ t: String, _ u: String) {
            if finished || t.isEmpty { return }
            DispatchQueue.main.async {
                let first = self.token.isEmpty
                self.token = t
                if let url = URL(string: u, relativeTo: URL(string: self.parent.base)),
                   url.path.hasSuffix("/student/diary"),
                   let q = URLComponents(url: url, resolvingAgainstBaseURL: true)?.queryItems {
                    if let s = q.first(where: { $0.name == "studentId" })?.value, !s.isEmpty { self.studentId = s }
                    if let y = q.first(where: { $0.name == "yearId" })?.value, !y.isEmpty { self.yearId = y }
                    if !self.studentId.isEmpty {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { self.finish() }
                    }
                }
                if first {
                    self.parent.onMessage("Вход пойман — открываю дневник…")
                    DispatchQueue.main.asyncAfter(deadline: .now() + 4) { self.provoke() }
                }
            }
        }

        func provoke() {
            if finished || provoked { return }
            provoked = true
            if let u = URL(string: parent.base + "/angular/school/studentdiary/") {
                web?.load(URLRequest(url: u))
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 10) { [weak self] in
                guard let self = self, !self.finished, !self.token.isEmpty else { return }
                self.finish()
            }
        }

        func forceFinish() {
            if finished { return }
            if token.isEmpty {
                parent.onMessage("Токен ещё не пойман. Войди и открой дневник на сайте, потом нажми снова.")
                provoke()
                return
            }
            finish()
        }

        func finish() {
            if finished { return }
            finished = true
            let host = URL(string: parent.base)?.host ?? ""
            WKWebsiteDataStore.default().httpCookieStore.getAllCookies { cookies in
                let mine = cookies.filter { c in
                    let d = c.domain.hasPrefix(".") ? String(c.domain.dropFirst()) : c.domain
                    return host == d || host.hasSuffix("." + d)
                }
                let header = mine.map { "\($0.name)=\($0.value)" }.joined(separator: "; ")
                let r = NetLogin(base: self.parent.base, at: self.token, cookies: header,
                                 studentId: self.studentId, yearId: self.yearId)
                DispatchQueue.main.async { self.parent.onDone(r) }
            }
        }
    }
}
