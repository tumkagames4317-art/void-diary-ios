import SwiftUI

// MARK: - Система оценок

enum GradeScale: Int, CaseIterable, Identifiable {
    case five, ten, twelve, hundred, twenty, sixInv, letters
    var id: Int { rawValue }

    static var current: GradeScale {
        GradeScale(rawValue: UserDefaults.standard.integer(forKey: "gradeScale")) ?? .five
    }

    var name: String {
        ["5-балльная", "10-балльная", "12-балльная", "100-балльная", "20-балльная", "1–6, где 1 лучшая", "Буквы A–F"][rawValue]
    }

    var hint: String {
        ["Россия и большинство школ СНГ", "Беларусь, Молдова, Грузия, Армения, Латвия, Литва", "Украина",
         "Рейтинг, проценты, колледжи и вузы", "Франция, Бельгия, Португалия", "Германия, Швейцария (1 — «отлично»)",
         "США, Великобритания и международные школы"][rawValue]
    }

    var min: Int { 1 }
    var max: Int { [5, 10, 12, 100, 20, 6, 5][rawValue] }
    var inverted: Bool { self == .sixInv }
    var best: Int { inverted ? min : max }
    /// Худшая «журнальная» оценка: двойка в пятибалльной.
    var worst: Int { inverted ? max : (self == .five || self == .letters ? 2 : min) }

    /// Число шкалы из записи «12», «4+», «B»; nil — не оценка («н», «зач»).
    func value(_ s: String) -> Double? {
        let x = s.trimmingCharacters(in: .whitespaces).uppercased()
        guard let ch = x.first else { return nil }
        if self == .letters {
            switch ch {
            case "A", "А": return 5
            case "B", "В": return 4
            case "C", "С": return 3
            case "D": return 2
            case "E", "F", "Е": return 1
            default: break
            }
            if let d = ch.wholeNumberValue, d >= 1, d <= 5 { return Double(d) }
            return nil
        }
        let digits = x.prefix { $0.isNumber }.prefix(3)
        guard let v = Int(digits), v >= min, v <= max else { return nil }
        return Double(v)
    }

    /// Уровень для цвета: 5 отлично … 2 плохо.
    func tier(_ v: Double) -> Int {
        switch self {
        case .five, .letters: return Swift.max(2, Swift.min(5, Int(v.rounded())))
        case .sixInv:
            let r = Int(v.rounded())
            return r <= 1 ? 5 : r == 2 ? 4 : r <= 4 ? 3 : 2
        case .twelve: return v >= 10 ? 5 : v >= 7 ? 4 : v >= 4 ? 3 : 2
        case .ten: return v >= 9 ? 5 : v >= 7 ? 4 : v >= 5 ? 3 : 2
        case .hundred: return v >= 85 ? 5 : v >= 70 ? 4 : v >= 50 ? 3 : 2
        case .twenty:
            let f = (v - 1) / 19
            return f >= 0.8 ? 5 : f >= 0.6 ? 4 : f >= 0.5 ? 3 : 2
        }
    }

    func label(_ v: Int) -> String {
        if self == .letters { return v >= 5 ? "A" : v == 4 ? "B" : v == 3 ? "C" : v == 2 ? "D" : "F" }
        return String(v)
    }

    /// Итоговая: «,5» округляется к лучшей.
    func forecast(_ a: Double) -> Int {
        var f: Int
        if inverted {
            f = Int((a - 1e-9).rounded(.up))
            if Double(f) - a >= 0.5 - 1e-9 { f -= 1 }
        } else {
            f = Int((a + 1e-9).rounded(.down))
            if a - Double(f) >= 0.5 - 1e-9 { f += 1 }
        }
        let lo = self == .five ? 2 : min
        return Swift.max(lo, Swift.min(max, f))
    }

    /// Кнопки быстрого ввода, от лучшей к худшей.
    var quick: [String] {
        switch self {
        case .letters: return ["A", "B", "C", "D", "F"]
        case .hundred: return ["100", "90", "80", "70", "60"]
        case .twenty: return ["20", "18", "16", "14", "12", "10"]
        case .sixInv: return ["1", "2", "3", "4", "5", "6"]
        default: return stride(from: max, through: Swift.max(min, max - 5), by: -1).map(String.init)
        }
    }

    func fmt(_ v: Double?) -> String {
        guard let v = v else { return "—" }
        return String(format: self == .hundred ? "%.1f" : "%.2f", v).replacingOccurrences(of: ".", with: ",")
    }

    var describe: String {
        name + " (" + (inverted ? "1 — лучшая, 6 — худшая" : "от \(label(min)) до \(label(max))") + ")"
    }
}

// MARK: - Учебный год

struct Span: Identifiable, Codable, Hashable {
    var id = UUID().uuidString
    var name: String
    var from: String   // yyyy-MM-dd
    var to: String
    /// 0 праздник, 1 каникулы (ориентировочно), 2 свои
    var kind: Int

    func has(_ d: String) -> Bool { from <= d && d <= to }
    var days: Int {
        guard let a = D.date(from), let b = D.date(to) else { return 1 }
        return (D.cal.dateComponents([.day], from: a, to: b).day ?? 0) + 1
    }
    var range: String {
        from == to ? D.pretty(from) : D.pretty(from) + " – " + D.pretty(to)
    }
}

struct Period: Identifiable {
    var id: String { name }
    var name: String
    var from: String
    var to: String
}

enum YearSystem: Int, CaseIterable, Identifiable {
    case quarters, trimesters, halves, modules, custom
    var id: Int { rawValue }

    static var current: YearSystem {
        YearSystem(rawValue: UserDefaults.standard.integer(forKey: "yearSystem")) ?? .quarters
    }

    var name: String { ["Четверти", "Триместры", "Полугодия (семестры)", "Модули 5+1", "Свои даты"][rawValue] }
    var hint: String {
        ["4 периода, каникулы осенью, зимой и весной — как в большинстве школ",
         "3 периода, есть короткие февральские каникулы",
         "2 периода — старшие классы, колледжи, вузы",
         "5 недель учёбы, неделя отдыха — модульный график",
         "Периоды делятся по каникулам, которые добавишь сам"][rawValue]
    }
}

enum SchoolYear {
    static var cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone.current
        c.firstWeekday = 2
        return c
    }()

    static func day(_ y: Int, _ m: Int, _ d: Int) -> Date {
        cal.date(from: DateComponents(year: y, month: m, day: d)) ?? Date()
    }

    static func add(_ d: Date, _ days: Int) -> Date { cal.date(byAdding: .day, value: days, to: d) ?? d }

    /// 1 = воскресенье … 7 = суббота
    static func weekday(_ d: Date) -> Int { cal.component(.weekday, from: d) }

    static func lastSaturday(onOrBefore d: Date) -> Date {
        var x = d
        while weekday(x) != 7 { x = add(x, -1) }
        return x
    }

    static func sunday(onOrAfter d: Date) -> Date {
        var x = d
        while weekday(x) != 1 { x = add(x, 1) }
        return x
    }

    static func monday(onOrBefore d: Date) -> Date {
        var x = d
        while weekday(x) != 2 { x = add(x, -1) }
        return x
    }

    static func schoolYear(_ d: Date = Date()) -> Int {
        let c = cal.dateComponents([.year, .month], from: d)
        return (c.month ?? 9) >= 9 ? (c.year ?? 2026) : (c.year ?? 2026) - 1
    }

    static func span(_ name: String, _ a: Date, _ b: Date, _ kind: Int = 1) -> Span {
        Span(id: name + D.str(a), name: name, from: D.str(a), to: D.str(b), kind: kind)
    }

    static func winterEnd(_ n: Int) -> Date { sunday(onOrAfter: day(n, 1, 8)) }

    static func breaks(_ sy: Int, _ sys: YearSystem = YearSystem.current) -> [Span] {
        let n = sy + 1
        switch sys {
        case .custom: return []
        case .modules: return moduleBreaks(sy)
        case .trimesters:
            let autumn = lastSaturday(onOrBefore: day(sy, 11, 4))
            let feb = lastSaturday(onOrBefore: day(n, 2, 23))
            let spring = lastSaturday(onOrBefore: day(n, 4, 30))
            return [span("Осенние каникулы", autumn, add(autumn, 8)),
                    span("Зимние каникулы", day(sy, 12, 29), winterEnd(n)),
                    span("Февральские каникулы", feb, add(feb, 8)),
                    span("Весенние каникулы", spring, add(spring, 8)),
                    span("Летние каникулы", day(n, 6, 1), day(n, 8, 31))]
        default:
            let autumn = lastSaturday(onOrBefore: day(sy, 10, 31))
            let spring = lastSaturday(onOrBefore: day(n, 3, 31))
            return [span("Осенние каникулы", autumn, add(autumn, 8)),
                    span("Зимние каникулы", day(sy, 12, 29), winterEnd(n)),
                    span("Весенние каникулы", spring, add(spring, 8)),
                    span("Летние каникулы", day(n, 6, 1), day(n, 8, 31))]
        }
    }

    static func moduleBreaks(_ y: Int) -> [Span] {
        var out: [Span] = []
        let summer = day(y + 1, 6, 1)
        var study = monday(onOrBefore: day(y, 9, 1))
        let winterFrom = day(y, 12, 29)
        let winterTo = winterEnd(y + 1)
        var winterDone = false
        var k = 1
        while true {
            let bFrom = add(study, 35)
            if !winterDone && add(bFrom, 6) >= day(y, 12, 22) {
                let from = (bFrom < winterFrom && bFrom > day(y, 12, 14)) ? add(bFrom, -2) : winterFrom
                out.append(span("Зимние каникулы", from, winterTo))
                study = add(winterTo, 1)
                winterDone = true
                k += 1
                continue
            }
            if bFrom >= add(summer, -10) { break }
            out.append(span("Каникулы после \(k) модуля", add(bFrom, -2), add(bFrom, 6)))
            study = add(bFrom, 7)
            k += 1
        }
        out.append(span("Летние каникулы", summer, day(y + 1, 8, 31)))
        return out
    }

    static func periods(_ sy: Int, _ sys: YearSystem = YearSystem.current) -> [Period] {
        let start = D.str(day(sy, 9, 1))
        let end = D.str(day(sy + 1, 5, 31))
        switch sys {
        case .trimesters:
            return [Period(name: "1 триместр", from: start, to: D.str(day(sy, 11, 30))),
                    Period(name: "2 триместр", from: D.str(day(sy, 12, 1)), to: D.str(add(day(sy + 1, 3, 1), -1))),
                    Period(name: "3 триместр", from: D.str(day(sy + 1, 3, 1)), to: end)]
        case .halves:
            return [Period(name: "1 полугодие", from: start, to: D.str(day(sy, 12, 31))),
                    Period(name: "2 полугодие", from: D.str(day(sy + 1, 1, 1)), to: end)]
        default: break
        }
        var br: [Span]
        let unit: String
        switch sys {
        case .modules:
            br = moduleBreaks(sy); unit = "модуль"
        case .custom:
            br = Holidays.custom.filter { $0.days >= 4 && $0.from > start && $0.to < end }; unit = "период"
            if br.isEmpty {
                return [Period(name: "1 полугодие", from: start, to: D.str(day(sy, 12, 31))),
                        Period(name: "2 полугодие", from: D.str(day(sy + 1, 1, 1)), to: end)]
            }
        default:
            br = breaks(sy, .quarters); unit = "четверть"
        }
        br.sort { $0.from < $1.from }
        var out: [Period] = []
        var from = start
        var k = 1
        for s in br {
            if s.from <= from || s.from > end {
                if s.to > from && s.from <= end, let t = D.date(s.to) { from = D.str(add(t, 1)) }
                continue
            }
            if let f = D.date(s.from) { out.append(Period(name: "\(k) \(unit)", from: from, to: D.str(add(f, -1)))) }
            k += 1
            if let t = D.date(s.to) { from = D.str(add(t, 1)) }
        }
        if from <= end { out.append(Period(name: "\(k) \(unit)", from: from, to: end)) }
        return out
    }

    static func currentPeriod(_ d: Date = Date()) -> Period? {
        let s = D.str(d)
        return periods(schoolYear(d)).first { $0.from <= s && s <= $0.to }
    }

    static var describe: String {
        var b = "Учебный год: \(YearSystem.current.name.lowercased())."
        if let p = currentPeriod() { b += " Сейчас \(p.name) (до \(D.pretty(p.to)))." }
        b += " Оценки: \(GradeScale.current.describe)."
        return b
    }
}

// MARK: - Каникулы и праздники

enum Holidays {
    static var custom: [Span] {
        get {
            guard let d = UserDefaults.standard.data(forKey: "customHolidays"),
                  let l = try? JSONDecoder().decode([Span].self, from: d) else { return [] }
            return l.sorted { $0.from < $1.from }
        }
        set {
            UserDefaults.standard.set(try? JSONEncoder().encode(newValue), forKey: "customHolidays")
        }
    }

    static var showSchool: Bool {
        get { UserDefaults.standard.object(forKey: "holSchool") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "holSchool") }
    }

    static func federal(_ y: Int) -> [Span] {
        let d = SchoolYear.day
        return [SchoolYear.span("Новогодние праздники", d(y, 1, 1), d(y, 1, 8), 0),
                SchoolYear.span("День защитника Отечества", d(y, 2, 23), d(y, 2, 23), 0),
                SchoolYear.span("8 Марта", d(y, 3, 8), d(y, 3, 8), 0),
                SchoolYear.span("Праздник Весны и Труда", d(y, 5, 1), d(y, 5, 1), 0),
                SchoolYear.span("День Победы", d(y, 5, 9), d(y, 5, 9), 0),
                SchoolYear.span("День России", d(y, 6, 12), d(y, 6, 12), 0),
                SchoolYear.span("День народного единства", d(y, 11, 4), d(y, 11, 4), 0)]
    }

    static func all(_ around: Date = Date()) -> [Span] {
        let sy = SchoolYear.schoolYear(around)
        var l: [Span] = []
        for y in (sy - 1)...(sy + 2) { l += federal(y) }
        if showSchool { for y in (sy - 1)...(sy + 1) { l += SchoolYear.breaks(y) } }
        l += custom
        return l.sorted { $0.from < $1.from }
    }

    /// Ближайшие каникулы (или длинные праздники/свои дни), которые ещё не закончились.
    static func next(_ today: Date = Date()) -> Span? {
        let t = D.str(today)
        return all(today).first { $0.to >= t && ($0.kind == 1 || $0.days >= 3) }
    }

    static func current(_ today: Date = Date()) -> Span? {
        let t = D.str(today)
        let hits = all(today).filter { $0.has(t) }
        return hits.first { $0.kind == 2 } ?? hits.first { $0.kind == 0 } ?? hits.first
    }

    static var summary: String {
        let t = D.str(Date())
        return all().filter { $0.to >= t }.prefix(6).map {
            "\($0.name): \($0.from)..\($0.to)" + ($0.kind == 1 ? " (ориентировочно)" : "")
        }.joined(separator: "\n")
    }
}

// MARK: - Экран «Учебный год и оценки»

struct SchoolSettingsView: View {
    @AppStorage("gradeScale") private var scale = 0
    @AppStorage("yearSystem") private var system = 0
    @AppStorage("yearSet") private var yearSet = false
    @AppStorage("holSchool") private var holSchool = true
    @State private var custom: [Span] = Holidays.custom
    @State private var adding = false
    @Environment(\.presentationMode) private var presentation
    var showsDone = true

    var body: some View {
        ZStack {
            VoidBackground()
            ScreenScroll {
                VStack(alignment: .leading, spacing: 16) {
                    Text("От этого зависят цвета оценок, средний балл, прогноз итоговой, периоды и каникулы.")
                        .font(.system(size: 13.5)).foregroundColor(Theme.dim)
                    VStack(alignment: .leading, spacing: 8) {
                        SectionLabel("Система оценок")
                        ForEach(GradeScale.allCases) { g in
                            pickRow(g.name, g.hint, scale == g.rawValue) { scale = g.rawValue }
                        }
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        SectionLabel("Учебный год")
                        ForEach(YearSystem.allCases) { y in
                            pickRow(y.name, y.hint, system == y.rawValue) { system = y.rawValue }
                        }
                    }
                    periodsCard
                    customCard
                    if showsDone {
                        PrimaryButton(title: "Готово") {
                            yearSet = true
                            presentation.wrappedValue.dismiss()
                        }
                    }
                }
                .padding(16)
            }
        }
        .navigationTitle("Учебный год и оценки")
        .navigationBarTitleDisplayMode(.inline)
        .onDisappear { yearSet = true }
        .sheet(isPresented: $adding) {
            HolidayEditor { s in
                var l = Holidays.custom
                l.append(s)
                Holidays.custom = l
                custom = Holidays.custom
            }
        }
    }

    func pickRow(_ title: String, _ sub: String, _ on: Bool, _ tap: @escaping () -> Void) -> some View {
        Button(action: tap) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.system(size: 16, weight: .semibold, design: .rounded)).foregroundColor(Theme.text)
                    Text(sub).font(.system(size: 12.5)).foregroundColor(Theme.dim)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                Image(systemName: on ? "largecircle.fill.circle" : "circle")
                    .font(.system(size: 18))
                    .foregroundColor(on ? Color.accentColor : Theme.dim)
            }
            .padding(.horizontal, 14).padding(.vertical, 11)
            .liquid(RoundedRectangle(cornerRadius: 16, style: .continuous), tint: on ? Color.accentColor.opacity(0.35) : nil, interactive: true,
                    fill: on ? Theme.card : Color.clear, line: on ? Color.accentColor.opacity(0.8) : Theme.line)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    var periodsCard: some View {
        let sy = SchoolYear.schoolYear()
        let sys = YearSystem(rawValue: system) ?? .quarters
        let t = D.str(Date())
        let br = sys == .custom ? custom : SchoolYear.breaks(sy, sys)
        return VStack(alignment: .leading, spacing: 6) {
            SectionLabel("Периоды и каникулы")
            ForEach(SchoolYear.periods(sy, sys)) { p in
                line(p.name, D.pretty(p.from) + " – " + D.pretty(p.to), p.from <= t && t <= p.to)
            }
            if !br.isEmpty {
                Divider().padding(.vertical, 4)
                ForEach(br) { s in line(s.name, s.range, s.has(t)) }
            }
            Text(sys == .custom ? "Добавь свои каникулы ниже — по ним год разделится на периоды."
                                : "Даты ориентировочные: у каждой школы могут сдвигаться на пару дней. Точные добавь ниже — они важнее.")
                .font(.system(size: 12)).foregroundColor(Theme.dim).padding(.top, 4)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(pad: 16)
    }

    func line(_ a: String, _ b: String, _ now: Bool) -> some View {
        HStack {
            Text(a + (now ? " · сейчас" : ""))
                .font(.system(size: 14, weight: now ? .bold : .medium, design: .rounded))
                .foregroundColor(now ? Theme.text : Theme.text.opacity(0.85))
            Spacer(minLength: 8)
            Text(b).font(.system(size: 13)).foregroundColor(Theme.dim)
        }
    }

    var customCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionLabel("Свои каникулы и выходные")
            Toggle("Ориентировочные школьные каникулы", isOn: $holSchool)
                .font(.system(size: 14))
            if custom.isEmpty {
                Text("Карантин, день здоровья, каникулы твоей школы по другим датам — добавь сюда.")
                    .font(.system(size: 12.5)).foregroundColor(Theme.dim)
            }
            ForEach(custom) { s in
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(s.name).font(.system(size: 15, weight: .semibold)).foregroundColor(Theme.text)
                        Text(s.range).font(.system(size: 12.5)).foregroundColor(Theme.dim)
                    }
                    Spacer()
                    Button {
                        Holidays.custom = Holidays.custom.filter { $0.id != s.id }
                        custom = Holidays.custom
                    } label: { Image(systemName: "xmark").foregroundColor(Theme.dim) }
                    .buttonStyle(.plain)
                }
            }
            Button("+ Добавить") { adding = true }
                .font(.system(size: 15, weight: .semibold))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(pad: 16)
    }
}

struct HolidayEditor: View {
    var onSave: (Span) -> Void
    @Environment(\.presentationMode) private var presentation
    @State private var name = ""
    @State private var from = Date()
    @State private var to = Date()

    var body: some View {
        Nav {
            Form {
                TextField("Название (например, «Каникулы»)", text: $name)
                DatePicker("С", selection: $from, displayedComponents: .date)
                DatePicker("По", selection: $to, in: from..., displayedComponents: .date)
            }
            .hideFormBackground()
            .background(VoidBackground())
            .navigationTitle("Свой выходной")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Отмена") { presentation.wrappedValue.dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Добавить") {
                        let n = name.trimmingCharacters(in: .whitespaces)
                        onSave(Span(name: n.isEmpty ? "Свой выходной" : n, from: D.str(from), to: D.str(max(from, to)), kind: 2))
                        presentation.wrappedValue.dismiss()
                    }
                }
            }
        }
    }
}

/// Компактный блок для первого запуска: две строки выбора и одна строка про каникулы.
struct SchoolQuickSetup: View {
    @AppStorage("gradeScale") private var scale = 0
    @AppStorage("yearSystem") private var system = 0
    @State private var more = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionLabel("Твоя школа")
            Text("Оценки").font(.system(size: 14, weight: .semibold)).foregroundColor(Theme.text)
            chips(GradeScale.allCases.map { $0.name }, scale) { scale = $0 }
            Text(GradeScale(rawValue: scale)?.hint ?? "").font(.system(size: 12)).foregroundColor(Theme.dim)
            Text("Учебный год").font(.system(size: 14, weight: .semibold)).foregroundColor(Theme.text)
            chips(YearSystem.allCases.map { $0.name }, system) { system = $0 }
            if let n = Holidays.next() {
                Text("Ближайшие: \(n.name.lowercased()) · \(n.range)" + (n.kind == 1 ? " (примерно)" : ""))
                    .font(.system(size: 12.5, weight: .medium)).foregroundColor(Theme.text.opacity(0.8))
            }
            Button("Указать точные даты каникул") { more = true }
                .font(.system(size: 14, weight: .semibold))
                .sheet(isPresented: $more) {
                    Nav { SchoolSettingsView() }
                }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(pad: 18)
    }

    func chips(_ items: [String], _ sel: Int, _ pick: @escaping (Int) -> Void) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(items.indices, id: \.self) { i in
                    Button { pick(i) } label: {
                        Text(items[i])
                            .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                            .padding(.horizontal, 12).padding(.vertical, 8)
                            .liquid(Capsule(), tint: sel == i ? Color.accentColor : nil, interactive: true,
                                    fill: sel == i ? Color.accentColor : Color.clear, line: sel == i ? Color.clear : Theme.line)
                            .foregroundColor(sel == i ? Theme.bg : Theme.text)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}
