import Foundation
import Security
import SwiftUI

// MARK: - Настройки API

/// Адрес и модель — в UserDefaults, ключ — в связке ключей (Keychain).
enum AIConfig {
    static let defaultBase = "https://api.openai.com/v1"
    static let defaultModel = "gpt-4o-mini"

    static let presets: [(name: String, base: String, model: String)] = [
        ("OpenAI", "https://api.openai.com/v1", "gpt-4o-mini"),
        ("OpenRouter", "https://openrouter.ai/api/v1", "openai/gpt-4o-mini"),
        ("Groq", "https://api.groq.com/openai/v1", "llama-3.3-70b-versatile"),
        ("DeepSeek", "https://api.deepseek.com/v1", "deepseek-chat"),
        ("NVIDIA", "https://integrate.api.nvidia.com/v1", "meta/llama-3.3-70b-instruct"),
    ]

    static var base: String {
        get { UserDefaults.standard.string(forKey: "aiBase") ?? defaultBase }
        set { UserDefaults.standard.set(newValue.trimmingCharacters(in: .whitespacesAndNewlines), forKey: "aiBase") }
    }

    static var model: String {
        get { UserDefaults.standard.string(forKey: "aiModel") ?? defaultModel }
        set { UserDefaults.standard.set(newValue.trimmingCharacters(in: .whitespacesAndNewlines), forKey: "aiModel") }
    }

    static var hostLabel: String { URL(string: base)?.host ?? base }

    private static let service = "com.voiddiary.app.ai"

    static var key: String {
        get {
            let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                    kSecAttrService as String: service,
                                    kSecAttrAccount as String: "key",
                                    kSecReturnData as String: true,
                                    kSecMatchLimit as String: kSecMatchLimitOne]
            var out: AnyObject?
            guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return "" }
            return String(data: d, encoding: .utf8) ?? ""
        }
        set {
            let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                    kSecAttrService as String: service,
                                    kSecAttrAccount as String: "key"]
            SecItemDelete(q as CFDictionary)
            let v = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !v.isEmpty else { return }
            var add = q
            add[kSecValueData as String] = Data(v.utf8)
            add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
            SecItemAdd(add as CFDictionary, nil)
        }
    }

    static func endpoint(_ path: String) -> URL? {
        var b = base
        while b.hasSuffix("/") { b.removeLast() }
        if b.hasSuffix("/chat/completions") { b = String(b.dropLast("/chat/completions".count)) }
        return URL(string: b + path)
    }
}

// MARK: - Чат

struct ChatMsg: Identifiable, Codable, Equatable {
    var id = UUID().uuidString
    var role: String      // user / assistant
    var text: String
}

@MainActor
final class Assistant: ObservableObject {
    @Published var messages: [ChatMsg] = []
    @Published var busy = false
    @Published var error = ""
    private var task: Task<Void, Never>?

    init() {
        if let d = UserDefaults.standard.data(forKey: "aiChat"), let l = try? JSONDecoder().decode([ChatMsg].self, from: d) {
            messages = l
        }
        if Demo.screen == "ai" && messages.isEmpty {
            messages = [ChatMsg(role: "user", text: "Что задано на завтра?"),
                        ChatMsg(role: "assistant", text: "На завтра три задания:\n• **Алгебра** — № 214–218\n• **Физика** — параграф 12, вопросы в конце\n• **История** — конспект по реформам\n\nНачни с алгебры: по ней средний 3,6, и до четвёрки не хватает пары хороших оценок.")]
        }
    }

    private func persist() {
        UserDefaults.standard.set(try? JSONEncoder().encode(Array(messages.suffix(40))), forKey: "aiChat")
    }

    func clear() {
        stop()
        messages = []
        error = ""
        persist()
    }

    func stop() {
        task?.cancel()
        task = nil
        busy = false
    }

    func send(_ text: String, model app: AppModel) {
        let q = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty, !busy else { return }
        error = ""
        messages.append(ChatMsg(role: "user", text: q))
        messages.append(ChatMsg(role: "assistant", text: ""))
        busy = true
        let context = Self.context(app)
        let history = messages.dropLast().suffix(16).map { ["role": $0.role, "content": $0.text] }
        task = Task { [weak self] in
            await self?.run(context: context, history: Array(history))
        }
    }

    private func appendToLast(_ s: String) {
        guard !messages.isEmpty else { return }
        messages[messages.count - 1].text += s
    }

    private func run(context: String, history: [[String: String]]) async {
        defer {
            busy = false
            if let last = messages.last, last.role == "assistant", last.text.isEmpty { messages.removeLast() }
            persist()
        }
        let key = AIConfig.key
        guard !key.isEmpty else { error = "Нет ключа API: настройки → Ассистент."; return }
        guard let url = AIConfig.endpoint("/chat/completions") else { error = "Неверный адрес API."; return }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 120
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("Bearer " + key, forHTTPHeaderField: "Authorization")
        req.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        var msgs: [[String: String]] = [["role": "system", "content": context]]
        msgs += history
        let body: [String: Any] = ["model": AIConfig.model, "stream": true, "temperature": 0.4, "messages": msgs]
        req.httpBody = try? JSONSerialization.data(withJSONObject: body)
        do {
            let (bytes, resp) = try await URLSession.shared.bytes(for: req)
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            if code >= 400 {
                var raw = ""
                for try await line in bytes.lines {
                    raw += line
                    if raw.count > 2000 { break }
                }
                error = Self.explain(code, raw)
                return
            }
            var plain = ""
            for try await line in bytes.lines {
                if Task.isCancelled { break }
                let l = line.trimmingCharacters(in: .whitespaces)
                if l.hasPrefix("data:") {
                    let payload = l.dropFirst(5).trimmingCharacters(in: .whitespaces)
                    if payload == "[DONE]" { break }
                    if let d = payload.data(using: .utf8),
                       let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
                       let ch = (o["choices"] as? [[String: Any]])?.first {
                        if let delta = ch["delta"] as? [String: Any], let c = delta["content"] as? String {
                            appendToLast(c)
                        } else if let m = ch["message"] as? [String: Any], let c = m["content"] as? String {
                            appendToLast(c)
                        }
                    }
                } else if !l.isEmpty {
                    plain += l   // сервис ответил без стрима — обычным JSON
                }
            }
            if let last = messages.last, last.text.isEmpty, !plain.isEmpty,
               let d = plain.data(using: .utf8),
               let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
               let m = ((o["choices"] as? [[String: Any]])?.first?["message"] as? [String: Any])?["content"] as? String {
                appendToLast(m)
            }
            if messages.last?.text.isEmpty ?? false { error = "Сервис ничего не ответил. Проверь модель в настройках." }
        } catch is CancellationError {
        } catch {
            if (error as? URLError)?.code == .cancelled { return }
            self.error = "Нет связи с \(AIConfig.hostLabel): \(error.localizedDescription)"
        }
    }

    static func explain(_ code: Int, _ raw: String) -> String {
        var msg = raw
        if let d = raw.data(using: .utf8), let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any] {
            if let e = o["error"] as? [String: Any], let m = e["message"] as? String { msg = m }
            else if let m = o["message"] as? String { msg = m }
            else if let m = o["detail"] as? String { msg = m }
        }
        let head: String
        switch code {
        case 401, 403: head = "Ключ не подошёл (\(code))"
        case 404: head = "Нет такой модели или адреса (404)"
        case 429: head = "Слишком много запросов или кончились деньги на счёте (429)"
        default: head = "Ошибка сервиса (\(code))"
        }
        return head + (msg.isEmpty ? "" : ": " + String(msg.prefix(300)))
    }

    /// Что ассистент знает о дневнике: сегодня, завтра, несделанная домашка, оценки, учебный год.
    static func context(_ m: AppModel) -> String {
        let now = Date()
        let f = DateFormatter()
        f.locale = Locale(identifier: "ru_RU")
        f.dateFormat = "EEEE, d MMMM yyyy, HH:mm"
        var s = "Ты — помощник в школьном дневнике Void Diary. Отвечай по-русски, коротко и по делу. "
        s += "Помогай с домашкой (объясняй, а не просто решай), расписанием и оценками. Опирайся на данные ниже; если данных нет — так и скажи.\n"
        s += "Сейчас: \(f.string(from: now)).\n"
        s += SchoolYear.describe + "\n"
        func day(_ d: Date, _ title: String) {
            let l = m.lessons(on: d).filter { !$0.cancelled }
            if l.isEmpty { s += "\(title): уроков нет.\n"; return }
            s += "\(title):\n" + l.map { "  \($0.start)–\($0.end) \($0.subject)" + ($0.room.isEmpty ? "" : ", каб. \($0.room)") }.joined(separator: "\n") + "\n"
        }
        day(now, "Уроки сегодня")
        day(D.add(now, days: 1), "Уроки завтра")
        let pending = m.homework.filter { !m.isDone($0) }.sorted { $0.due < $1.due }.prefix(25)
        if pending.isEmpty {
            s += "Несделанной домашки нет.\n"
        } else {
            s += "Несделанная домашка:\n" + pending.map { "  до \($0.due) — \($0.subject): \($0.text.prefix(220))" }.joined(separator: "\n") + "\n"
        }
        let scale = GradeScale.current
        var bySubject: [String: [Mark]] = [:]
        for mk in m.marks { bySubject[mk.subject, default: []].append(mk) }
        if !bySubject.isEmpty {
            s += "Оценки по предметам (средний, прогноз итоговой, последние):\n"
            for k in bySubject.keys.sorted() {
                let l = (bySubject[k] ?? []).sorted { $0.date < $1.date }
                let a = weightedAverage(l)
                let fc = a.map { scale.label(scale.forecast($0)) } ?? "—"
                s += "  \(k): \(fmtAvg(a)), итог \(fc); " + l.suffix(8).map { $0.value }.joined(separator: " ") + "\n"
            }
        }
        let hol = Holidays.summary
        if !hol.isEmpty { s += "Ближайшие каникулы и праздники:\n" + hol + "\n" }
        return s
    }
}

// MARK: - Экран чата

struct AssistantView: View {
    @EnvironmentObject var model: AppModel
    @StateObject private var ai = Assistant()
    @State private var input = ""
    @State private var config = false
    @Environment(\.presentationMode) private var presentation

    private let suggestions = ["Что задано на завтра?", "Какие предметы подтянуть?", "Сколько пятёрок нужно до 5 по алгебре?", "Когда каникулы?"]

    var body: some View {
        Nav {
            ZStack {
                VoidBackground()
                VStack(spacing: 0) {
                    ScrollViewReader { proxy in
                        ScreenScroll {
                            VStack(alignment: .leading, spacing: 10) {
                                if AIConfig.key.isEmpty { noKey }
                                if ai.messages.isEmpty && !AIConfig.key.isEmpty { hello }
                                ForEach(ai.messages) { m in bubble(m).id(m.id) }
                                if !ai.error.isEmpty {
                                    Text(ai.error).font(.system(size: 13)).foregroundColor(Theme.bad)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .card(pad: 12)
                                }
                                Color.clear.frame(height: 4).id("bottom")
                            }
                            .padding(16)
                        }
                        .onChange(of: ai.messages) { _ in
                            withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo("bottom", anchor: .bottom) }
                        }
                    }
                    inputBar
                }
            }
            .navigationTitle("Ассистент")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Закрыть") { presentation.wrappedValue.dismiss() } }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Menu {
                        Button("Очистить чат", role: .destructive) { ai.clear() }
                        Button("Адрес, ключ и модель") { config = true }
                    } label: { Image(systemName: "ellipsis.circle") }
                }
            }
            .sheet(isPresented: $config) { Nav { AIConfigView() } }
        }
    }

    var hello: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Спроси про расписание, домашку или оценки — ассистент видит твой дневник.")
                .font(.system(size: 14)).foregroundColor(Theme.dim)
            ForEach(suggestions, id: \.self) { q in
                Button { ai.send(q, model: model) } label: {
                    Text(q).font(.system(size: 14, weight: .medium, design: .rounded))
                        .foregroundColor(Theme.text)
                        .padding(.horizontal, 12).padding(.vertical, 8)
                        .overlay(Capsule().stroke(Theme.line, lineWidth: 1))
                }
                .buttonStyle(.plain)
            }
        }
    }

    var noKey: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Нужен ключ API").font(.system(size: 17, weight: .bold, design: .rounded)).foregroundColor(Theme.text)
            Text("Ассистент работает через OpenAI или совместимый сервис (OpenRouter, Groq, DeepSeek, NVIDIA…). Ключ хранится в связке ключей iPhone и уходит только выбранному сервису.")
                .font(.system(size: 13)).foregroundColor(Theme.dim)
            Button("Указать ключ") { config = true }.font(.system(size: 15, weight: .semibold))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(pad: 16)
    }

    func bubble(_ m: ChatMsg) -> some View {
        let mine = m.role == "user"
        return HStack {
            if mine { Spacer(minLength: 40) }
            Group {
                if m.text.isEmpty && ai.busy {
                    ProgressView().padding(.vertical, 4)
                } else {
                    Text(.init(m.text))
                        .font(.system(size: 15))
                        .textSelection(.enabled)
                }
            }
            .foregroundColor(mine ? Theme.bg : Theme.text)
            .padding(.horizontal, 14).padding(.vertical, 10)
            .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(mine ? Color.accentColor : Theme.card))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(mine ? Color.clear : Theme.line, lineWidth: 1))
            if !mine { Spacer(minLength: 24) }
        }
    }

    var inputBar: some View {
        HStack(spacing: 8) {
            TextField("Спроси или поручи…", text: $input)
                .textFieldStyle(.plain)
                .padding(.horizontal, 14).padding(.vertical, 11)
                .background(Capsule().fill(Theme.card))
                .overlay(Capsule().stroke(Theme.line, lineWidth: 1))
                .submitLabel(.send)
                .onSubmit(send)
            Button {
                if ai.busy { ai.stop() } else { send() }
            } label: {
                Image(systemName: ai.busy ? "stop.fill" : "arrow.up")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundColor(Theme.bg)
                    .frame(width: 42, height: 42)
                    .background(Circle().fill(Color.accentColor))
            }
            .buttonStyle(PressScale())
            .disabled(!ai.busy && input.trimmingCharacters(in: .whitespaces).isEmpty)
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .background(Theme.bg.opacity(0.96).ignoresSafeArea(edges: .bottom))
    }

    func send() {
        let q = input
        input = ""
        ai.send(q, model: model)
    }
}

// MARK: - Экран настроек API

struct AIConfigView: View {
    @State private var base = AIConfig.base
    @State private var model = AIConfig.model
    @State private var key = AIConfig.key
    @State private var status = ""
    @State private var checking = false
    @State private var models: [String] = []

    var body: some View {
        Form {
            Section {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(AIConfig.presets, id: \.name) { p in
                            Button(p.name) {
                                base = p.base
                                model = p.model
                                save()
                            }
                            .font(.system(size: 13, weight: .semibold))
                            .buttonStyle(.bordered)
                        }
                    }
                }
            } header: { Text("Сервис") } footer: { Text("Любой сервис с OpenAI-совместимым API: адрес вида …/v1.") }
            Section("Адрес и модель") {
                TextField("https://api.openai.com/v1", text: $base)
                    .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                TextField("Модель", text: $model)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                if !models.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(models.prefix(30), id: \.self) { m in
                                Button(m) { model = m; save() }
                                    .font(.system(size: 12, weight: .medium))
                                    .buttonStyle(.bordered)
                            }
                        }
                    }
                }
            }
            Section {
                SecureField("Ключ API", text: $key)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
            } header: { Text("Ключ") } footer: {
                Text("Хранится в связке ключей iPhone. Не публикуй ключ в чатах и на скриншотах: по нему тратят твой баланс.")
            }
            Section {
                Button(checking ? "Проверяю…" : "Проверить и загрузить список моделей") { Task { await check() } }
                    .disabled(checking)
                if !status.isEmpty {
                    Text(status).font(.system(size: 13)).foregroundColor(status.hasPrefix("Работает") ? Theme.text : Theme.bad)
                }
            }
        }
        .hideFormBackground()
        .background(VoidBackground())
        .navigationTitle("Ассистент: API")
        .navigationBarTitleDisplayMode(.inline)
        .onDisappear(perform: save)
        .onChange(of: key) { _ in save() }
    }

    func save() {
        AIConfig.base = base.isEmpty ? AIConfig.defaultBase : base
        AIConfig.model = model.isEmpty ? AIConfig.defaultModel : model
        AIConfig.key = key
    }

    func check() async {
        save()
        checking = true
        defer { checking = false }
        guard let url = AIConfig.endpoint("/models") else { status = "Неверный адрес."; return }
        var req = URLRequest(url: url)
        req.timeoutInterval = 20
        req.setValue("Bearer " + AIConfig.key, forHTTPHeaderField: "Authorization")
        do {
            let (d, resp) = try await URLSession.shared.data(for: req)
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            if code >= 400 {
                status = Assistant.explain(code, String(data: d, encoding: .utf8) ?? "")
                return
            }
            let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any]
            let list = ((o?["data"] as? [[String: Any]]) ?? []).compactMap { $0["id"] as? String }.sorted()
            models = list
            status = "Работает: \(AIConfig.hostLabel)" + (list.isEmpty ? "" : ", моделей: \(list.count)") +
                (list.isEmpty || list.contains(AIConfig.model) ? "" : ". Модели «\(AIConfig.model)» в списке нет — выбери из списка.")
        } catch {
            status = "Нет связи: \(error.localizedDescription)"
        }
    }
}
