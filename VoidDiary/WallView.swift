import SwiftUI

enum AddSheet: String, Identifiable {
    case homework, lesson, mark
    var id: String { rawValue }
}

/// Стена: точечные часы со свечением, полоска дня, капли-домашка. Анимации только на прозрачности/масштабе/смещении.
struct WallView: View {
    @EnvironmentObject var model: AppModel
    @AppStorage("accent") private var accent = 0
    var openSettings: () -> Void
    var openTab: (Int) -> Void

    @State private var shown = false
    @State private var add: AddSheet?
    @State private var showSchool = Demo.screen == "school"
    @State private var showAI = Demo.screen == "ai"
    @AppStorage("yearSet") private var yearSet = false
    @AppStorage("gradeScale") private var scaleRaw = 0
    @AppStorage("yearSystem") private var systemRaw = 0

    static let glyph: [[String]] = [
        ["01110", "10001", "10011", "10101", "11001", "10001", "01110"],
        ["00100", "01100", "00100", "00100", "00100", "00100", "01110"],
        ["01110", "10001", "00001", "00010", "00100", "01000", "11111"],
        ["11111", "00010", "00100", "00010", "00001", "10001", "01110"],
        ["00010", "00110", "01010", "10010", "11111", "00010", "00010"],
        ["11111", "10000", "11110", "00001", "00001", "10001", "01110"],
        ["00110", "01000", "10000", "11110", "10001", "10001", "01110"],
        ["11111", "00001", "00010", "00100", "01000", "01000", "01000"],
        ["01110", "10001", "10001", "01110", "10001", "10001", "01110"],
        ["01110", "10001", "10001", "01111", "00001", "00010", "01100"],
    ]

    var body: some View {
        Nav {
            ZStack(alignment: .top) {
                VoidBackground()
                // свечение не должно расширять экран: на 375-точечных iPhone (XS, X, 6s) оно шире и растягивало всю стену
                Color.clear
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .overlay(Glow(color: Theme.accent(accent)), alignment: .top)
                    .clipped()
                    .allowsHitTesting(false)
                ScreenScroll(indicators: false) {
                    VStack(alignment: .leading, spacing: 16) {
                        topBar
                        TimelineView(.periodic(from: Date(), by: 20)) { ctx in
                            VStack(alignment: .leading, spacing: 16) {
                                headline(ctx.date)
                                DotClock(time: timeString(ctx.date), color: Theme.accent(accent))
                                DayBar(progress: dayProgress(ctx.date), color: Theme.accent(accent))
                            }
                        }
                        .padding(.vertical, 6)
                        holidayLine
                        appear(0) { drops }
                        appear(1) { tomorrow }
                        appear(2) { fresh }
                        if !model.status.isEmpty {
                            Text(model.status).font(.system(size: 12.5)).foregroundColor(Theme.bad)
                        }
                    }
                    .padding(.horizontal, 18)
                    .padding(.top, 8)
                    .padding(.bottom, 24)
                }
            }
            .navigationBarHidden(true)
            .sheet(item: $add) { a in
                switch a {
                case .homework:
                    HomeworkEditor(hw: Homework(id: "C|" + UUID().uuidString, subject: "", text: "",
                                                due: D.str(D.add(Date(), days: 1)), done: false, custom: true, edited: false))
                        .environmentObject(model)
                case .lesson:
                    LessonEditor(lesson: Lesson(id: "C|" + UUID().uuidString, date: D.str(Date()), start: "08:30", end: "09:15",
                                                subject: "", room: "", teacher: "", cancelled: false, custom: true, edited: false))
                        .environmentObject(model)
                case .mark:
                    MarkEditor(mark: Mark(id: "C|" + UUID().uuidString, subject: "", value: "5", weight: 1,
                                          date: D.str(Date()), note: "", custom: true, edited: false))
                        .environmentObject(model)
                }
            }
        }
        .onAppear { shown = true }
    }

    func appear<C: View>(_ i: Int, @ViewBuilder _ c: () -> C) -> some View {
        c()
            .opacity(shown ? 1 : 0)
            .offset(y: shown ? 0 : 18)
            .animation(.spring(response: 0.55, dampingFraction: 0.82).delay(0.25 + Double(i) * 0.12), value: shown)
    }

    // MARK: верх

    var topBar: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 1) {
                Text(D.dayLong.string(from: Date()).capitalizedFirst)
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .foregroundColor(Theme.dim)
                Text("Сегодня")
                    .font(.system(size: 32, weight: .bold, design: .rounded))
                    .foregroundColor(Theme.text)
            }
            Spacer()
            HStack(spacing: 10) {
                Button { showAI = true } label: { roundIcon("sparkles") }
                    .buttonStyle(PressScale())
                Menu {
                    Button("Домашку") { add = .homework }
                    Button("Урок") { add = .lesson }
                    Button("Оценку") { add = .mark }
                } label: { roundIcon("plus") }
                Button(action: openSettings) { roundIcon("gearshape.fill") }
                    .buttonStyle(PressScale())
            }
            .liquidGroup(spacing: 10)
        }
    }

    func roundIcon(_ name: String) -> some View {
        Image(systemName: name)
            .font(.system(size: 16, weight: .semibold))
            .foregroundColor(Theme.text)
            .frame(width: 40, height: 40)
            .liquid(Circle(), interactive: true)
            .contentShape(Circle())
    }

    // MARK: время

    func timeString(_ d: Date) -> String {
        let c = D.cal.dateComponents([.hour, .minute], from: d)
        return String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
    }

    func minutes(_ s: String) -> Int? {
        let p = s.split(separator: ":")
        guard p.count >= 2, let h = Int(p[0]), let m = Int(p[1]) else { return nil }
        return h * 60 + m
    }

    func nowMin(_ d: Date) -> Int {
        let c = D.cal.dateComponents([.hour, .minute], from: d)
        return (c.hour ?? 0) * 60 + (c.minute ?? 0)
    }

    func dayProgress(_ now: Date) -> Double {
        let today = model.lessons(on: now).filter { !$0.cancelled }
        let cur = nowMin(now)
        if let f = today.first.flatMap({ minutes($0.start) }), let l = today.last.flatMap({ minutes($0.end) }), l > f {
            return min(1, max(0, Double(cur - f) / Double(l - f)))
        }
        return 0
    }

    func headline(_ now: Date) -> some View {
        let today = model.lessons(on: now).filter { !$0.cancelled }
        let cur = nowMin(now)
        var text = "сегодня уроков нет"
        if !today.isEmpty {
            if let i = today.firstIndex(where: { (minutes($0.start) ?? 0) <= cur && cur < (minutes($0.end) ?? 0) }) {
                text = "сейчас · \(i + 1) урок · " + today[i].subject.lowercased()
            } else if let i = today.firstIndex(where: { (minutes($0.start) ?? 0) > cur }) {
                let d = (minutes(today[i].start) ?? cur) - cur
                text = "дальше · \(i + 1) урок · " + today[i].subject.lowercased() + (d < 120 ? " · через \(d) мин" : "")
            } else {
                text = "уроки на сегодня закончились"
            }
        }
        return Text(text)
            .font(.system(size: 14, weight: .medium, design: .rounded))
            .foregroundColor(Theme.dim)
            .lineLimit(1)
    }

    // MARK: каникулы — одной строкой, не на весь экран

    @ViewBuilder
    var holidayLine: some View {
        let today = Date()
        let t = D.str(today)
        if !yearSet {
            chip(icon: "calendar.badge.plus", text: "Каникулы и система оценок · указать", strong: true)
        } else if let c = Holidays.current(today), c.kind != 0 || c.days > 1 {
            chip(icon: "sun.max", text: "Сейчас \(c.name.lowercased()) · до \(D.pretty(c.to))", strong: false)
        } else if let n = Holidays.next(today), let f = D.date(n.from), n.from > t {
            let days = D.cal.dateComponents([.day], from: D.cal.startOfDay(for: today), to: f).day ?? 0
            if days <= 45 {
                chip(icon: "sun.max", text: "\(n.name) " + (days == 1 ? "завтра" : "через \(days) дн.") + " · \(n.range)", strong: false)
            }
        }
    }

    func chip(icon: String, text: String, strong: Bool) -> some View {
        Button { showSchool = true } label: {
            HStack(spacing: 6) {
                Image(systemName: icon).font(.system(size: 12, weight: .semibold))
                Text(text).font(.system(size: 12.5, weight: .semibold, design: .rounded)).lineLimit(1).minimumScaleFactor(0.8)
            }
            .foregroundColor(strong ? Theme.text : Theme.dim)
            .padding(.horizontal, 12).padding(.vertical, 7)
            .liquid(Capsule(), tint: strong ? Theme.accent(accent).opacity(0.28) : nil, interactive: true,
                    fill: strong ? Theme.card : Color.clear, line: strong ? Theme.accent(accent).opacity(0.7) : Theme.line)
        }
        .buttonStyle(PressScale())
        .sheet(isPresented: $showSchool) { Nav { SchoolSettingsView() } }
        .background(EmptyView().sheet(isPresented: $showAI) { AssistantView().environmentObject(model) })
    }

    // MARK: капли

    var pending: [Homework] {
        model.homework.filter { !model.isDone($0) }.sorted { $0.due < $1.due }
    }

    var drops: some View {
        let list = Array(pending.prefix(8))
        let rows = [Array(list.prefix(4)), Array(list.dropFirst(4))]
        // 4 капли до 78pt + зазоры + сдвиг второго ряда = 368pt: на 375pt-экране (внутри карточки 307pt) это шире экрана и растягивало всю стену
        let room = UIScreen.main.bounds.width - 36 - 32
        let k = min(1, room / 368)
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                SectionLabel("Капли · домашка")
                Text("\(pending.count)").font(.system(size: 12, weight: .bold, design: .rounded)).foregroundColor(Theme.dim)
            }
            if list.isEmpty {
                Text("Всё сделано").font(.system(size: 15, weight: .medium, design: .rounded)).foregroundColor(Theme.dim)
            } else {
                VStack(spacing: 8) {
                    ForEach(0..<2, id: \.self) { r in
                        if !rows[r].isEmpty {
                            HStack(spacing: 10 * k) {
                                ForEach(Array(rows[r].enumerated()), id: \.element.id) { idx, h in
                                    Drop(hw: h, index: idx + r * 4, accent: Theme.accent(accent), scale: k) { model.toggleDone(h) }
                                }
                                if rows[r].count < 4 { Spacer(minLength: 0) }
                            }
                            .padding(.leading, r == 1 ? 26 * k : 0)
                        }
                    }
                }
                if pending.count > 8 {
                    Button { openTab(1) } label: {
                        Text("ещё \(pending.count - 8)").font(.system(size: 13, weight: .semibold)).foregroundColor(Theme.dim)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(pad: 16)
    }

    // MARK: завтра

    var tomorrow: some View {
        let d = D.add(Date(), days: 1)
        let list = model.lessons(on: d).filter { !$0.cancelled }
        return VStack(alignment: .leading, spacing: 10) {
            SectionLabel("Завтра")
            if list.isEmpty {
                Text("Уроков нет").font(.system(size: 15, weight: .medium, design: .rounded)).foregroundColor(Theme.dim)
            } else {
                ForEach(list) { l in
                    HStack {
                        Text(l.start).font(.system(size: 13, weight: .semibold, design: .rounded)).foregroundColor(Theme.dim)
                            .frame(width: 46, alignment: .leading)
                        Text(l.subject).font(.system(size: 15, weight: .medium, design: .rounded)).foregroundColor(Theme.text)
                        Spacer()
                        if !l.room.isEmpty {
                            Text(l.room).font(.system(size: 12)).foregroundColor(Theme.dim)
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(pad: 16)
    }

    // MARK: свежие оценки

    var fresh: some View {
        let list = Array(model.marks.sorted { $0.date > $1.date }.prefix(8))
        return VStack(alignment: .leading, spacing: 10) {
            SectionLabel("Свежие оценки")
            if list.isEmpty {
                Text("Оценок пока нет").font(.system(size: 15, weight: .medium, design: .rounded)).foregroundColor(Theme.dim)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(list) { m in
                            VStack(spacing: 4) {
                                MarkChip(value: m.value, weight: m.weight)
                                Text(String(m.subject.replacingOccurrences(of: " ", with: "").prefix(3)).uppercased())
                                    .font(.system(size: 10, weight: .semibold, design: .rounded))
                                    .foregroundColor(Theme.dim)
                            }
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(pad: 16)
    }
}

// MARK: свечение

struct Glow: View {
    let color: Color
    @State private var on = false

    var body: some View {
        ZStack {
            RadialGradient(colors: [color.opacity(0.42), color.opacity(0)], center: .center, startRadius: 0, endRadius: 190)
                .frame(width: 380, height: 380)
                .offset(x: -30, y: 0)
                .scaleEffect(on ? 1.12 : 0.9)
                .opacity(on ? 1 : 0.65)
            RadialGradient(colors: [color.opacity(0.22), color.opacity(0)], center: .center, startRadius: 0, endRadius: 150)
                .frame(width: 300, height: 300)
                .offset(x: 120, y: 300)
                .scaleEffect(on ? 0.9 : 1.1)
        }
        .allowsHitTesting(false)
        .onAppear {
            withAnimation(.easeInOut(duration: 3.6).repeatForever(autoreverses: true)) { on = true }
        }
    }
}

// MARK: часы

struct ClockDot: Identifiable {
    let id: String
    let x: Int
    let y: Int
}

struct DotClock: View {
    let time: String
    let color: Color
    @State private var intro = false
    @State private var pulse = false

    var dots: [ClockDot] {
        let digits = time.compactMap { $0.wholeNumberValue }
        guard digits.count == 4 else { return [] }
        let xs = [0, 6, 14, 20]
        var out: [ClockDot] = []
        for (i, d) in digits.enumerated() {
            let g = WallView.glyph[d]
            for row in 0..<7 {
                let chars = Array(g[row])
                for k in 0..<5 where chars[k] == "1" {
                    out.append(ClockDot(id: "\(i)-\(k)-\(row)", x: xs[i] + k, y: row))
                }
            }
        }
        return out
    }

    var body: some View {
        GeometryReader { g in
            let cell = g.size.width / 25
            ZStack(alignment: .topLeading) {
                Canvas { ctx, size in
                    var p = Path()
                    let r = cell * 0.12
                    for row in 0..<7 {
                        for c in 0..<25 {
                            p.addEllipse(in: CGRect(x: (CGFloat(c) + 0.5) * cell - r, y: (CGFloat(row) + 0.5) * cell - r, width: r * 2, height: r * 2))
                        }
                    }
                    ctx.fill(p, with: .color(Theme.text.opacity(0.12)))
                }
                ForEach(dots) { d in
                    Circle()
                        .fill(color)
                        .frame(width: cell * 0.8, height: cell * 0.8)
                        .scaleEffect(intro ? 1 : 0.05)
                        .opacity(intro ? 1 : 0)
                        .offset(x: (CGFloat(d.x) + 0.1) * cell, y: (CGFloat(d.y) + 0.1) * cell)
                        .animation(.spring(response: 0.5, dampingFraction: 0.7).delay(Double(d.x) * 0.018), value: intro)
                        .transition(.scale.combined(with: .opacity))
                }
                ForEach([2, 4], id: \.self) { row in
                    Circle()
                        .fill(color)
                        .frame(width: cell * 0.8, height: cell * 0.8)
                        .opacity(pulse ? 1 : 0.2)
                        .offset(x: 12.1 * cell, y: (CGFloat(row) + 0.1) * cell)
                }
            }
            .animation(.spring(response: 0.45, dampingFraction: 0.75), value: time)
        }
        .aspectRatio(25.0 / 7.0, contentMode: .fit)
        .onAppear {
            intro = true
            withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) { pulse = true }
        }
    }
}

struct DayBar: View {
    let progress: Double
    let color: Color
    @State private var shown = false

    var body: some View {
        GeometryReader { g in
            let n = 36
            let step = g.size.width / CGFloat(n)
            let d = min(step * 0.68, 8)
            HStack(spacing: 0) {
                ForEach(0..<n, id: \.self) { i in
                    let on = (Double(i) + 0.5) / Double(n) < progress
                    Circle()
                        .fill(on ? color : Theme.text.opacity(0.18))
                        .frame(width: d, height: d)
                        .frame(width: step)
                        .scaleEffect(shown ? 1 : 0.1)
                        .animation(.spring(response: 0.4, dampingFraction: 0.6).delay(0.4 + Double(i) * 0.015), value: shown)
                }
            }
        }
        .frame(height: 10)
        .onAppear { shown = true }
    }
}

// MARK: капля

struct Drop: View {
    let hw: Homework
    let index: Int
    let accent: Color
    var scale: CGFloat = 1
    var action: () -> Void
    @State private var up = false
    @State private var shown = false

    var size: CGFloat {
        let seed = hw.id.unicodeScalars.reduce(0) { ($0 + Int($1.value)) % 7 }
        return (62 + CGFloat(seed) * 2.6) * scale
    }

    var abbr: String {
        String(hw.subject.replacingOccurrences(of: " ", with: "").prefix(3)).uppercased()
    }

    var dueLabel: String {
        let today = D.str(Date())
        if hw.due < today { return "просрочено" }
        if hw.due == today { return "сегодня" }
        if hw.due == D.str(D.add(Date(), days: 1)) { return "завтра" }
        return D.pretty(hw.due)
    }

    var body: some View {
        Button(action: action) {
            ZStack {
                Circle()
                    .fill(LinearGradient(colors: [accent, accent.opacity(0.62)], startPoint: .topLeading, endPoint: .bottomTrailing))
                Circle()
                    .fill(LinearGradient(colors: [Color.white.opacity(0.35), Color.white.opacity(0)], startPoint: .top, endPoint: .center))
                    .padding(size * 0.08)
                VStack(spacing: 1) {
                    Text(abbr)
                        .font(.system(size: size * 0.27, weight: .heavy, design: .rounded))
                    Text(dueLabel)
                        .font(.system(size: size * 0.14, weight: .semibold, design: .rounded))
                        .opacity(0.85)
                }
                .foregroundColor(.white)
            }
            .frame(width: size, height: size)
            .contentShape(Circle())
        }
        .buttonStyle(PressScale())
        .scaleEffect(shown ? 1 : 0.2)
        .opacity(shown ? 1 : 0)
        .offset(y: up ? -5 : 5)
        .animation(.spring(response: 0.6, dampingFraction: 0.55).delay(0.3 + Double(index) * 0.07), value: shown)
        .onAppear {
            shown = true
            withAnimation(.easeInOut(duration: 2.2 + Double(index % 4) * 0.45).repeatForever(autoreverses: true)) { up = true }
        }
    }
}

extension String {
    var capitalizedFirst: String {
        guard let f = first else { return self }
        return String(f).uppercased() + dropFirst()
    }
}
