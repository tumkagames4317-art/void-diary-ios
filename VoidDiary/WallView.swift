import SwiftUI

/// «Стена» как в Android-версии: точечные часы, полоска дня, капли-домашка.
struct WallView: View {
    @EnvironmentObject var model: AppModel
    @AppStorage("accent") private var accent = 0
    var openSettings: () -> Void
    var openTab: (Int) -> Void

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
            ZStack {
                VoidBackground()
                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 18) {
                        TimelineView(.periodic(from: Date(), by: 1)) { ctx in
                            VStack(alignment: .leading, spacing: 14) {
                                headline(ctx.date)
                                clock(ctx.date)
                                dayBar(ctx.date)
                            }
                        }
                        drops
                        tomorrow
                        fresh
                        if !model.status.isEmpty {
                            Text(model.status)
                                .font(.system(size: 12.5))
                                .foregroundColor(Theme.markColor(2))
                        }
                    }
                    .padding(.horizontal, 22)
                    .padding(.top, 14)
                    .padding(.bottom, 20)
                }
            }
            .navigationBarHidden(true)
        }
    }

    // MARK: шапка

    func minutes(_ s: String) -> Int? {
        let p = s.split(separator: ":")
        guard p.count >= 2, let h = Int(p[0]), let m = Int(p[1]) else { return nil }
        return h * 60 + m
    }

    func nowMin(_ d: Date) -> Int {
        let c = D.cal.dateComponents([.hour, .minute], from: d)
        return (c.hour ?? 0) * 60 + (c.minute ?? 0)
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
        return HStack {
            Text(text)
                .font(.system(size: 13, weight: .medium, design: .rounded))
                .foregroundColor(Theme.dim)
                .lineLimit(1)
            Spacer()
            Button(action: openSettings) {
                Image(systemName: "gearshape")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundColor(Theme.text)
                    .frame(width: 38, height: 38)
                    .overlay(Circle().stroke(Theme.text.opacity(0.5), lineWidth: 1.2))
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: точечные часы

    func clock(_ now: Date) -> some View {
        let c = D.cal.dateComponents([.hour, .minute, .second], from: now)
        let h = c.hour ?? 0
        let m = c.minute ?? 0
        let colonOn = (c.second ?? 0) % 2 == 0
        let digits = [h / 10, h % 10, m / 10, m % 10]
        let col = Theme.accent(accent)
        return Canvas { ctx, size in
            let cell = size.width / 25
            let r = cell * 0.30
            var grid = Path()
            var lit = Path()
            // x-позиции: 0, 6, [12 двоеточие], 14, 20
            let xs = [0, 6, 14, 20]
            for row in 0..<7 {
                for colIdx in 0..<25 {
                    let rect = CGRect(x: (CGFloat(colIdx) + 0.5) * cell - r, y: (CGFloat(row) + 0.5) * cell - r, width: r * 2, height: r * 2)
                    grid.addEllipse(in: rect)
                }
            }
            for (i, d) in digits.enumerated() {
                let g = WallView.glyph[d]
                for row in 0..<7 {
                    let chars = Array(g[row])
                    for k in 0..<5 where chars[k] == "1" {
                        let x = (CGFloat(xs[i] + k) + 0.5) * cell
                        let y = (CGFloat(row) + 0.5) * cell
                        lit.addEllipse(in: CGRect(x: x - cell * 0.40, y: y - cell * 0.40, width: cell * 0.8, height: cell * 0.8))
                    }
                }
            }
            if colonOn {
                for row in [2, 4] {
                    let x = 12.5 * cell
                    let y = (CGFloat(row) + 0.5) * cell
                    lit.addEllipse(in: CGRect(x: x - cell * 0.40, y: y - cell * 0.40, width: cell * 0.8, height: cell * 0.8))
                }
            }
            ctx.fill(grid, with: .color(Theme.text.opacity(0.10)))
            ctx.fill(lit, with: .color(col))
        }
        .aspectRatio(25.0 / 7.0, contentMode: .fit)
    }

    // MARK: полоска дня

    func dayBar(_ now: Date) -> some View {
        let today = model.lessons(on: now).filter { !$0.cancelled }
        let cur = nowMin(now)
        var prog = 0.0
        if let f = today.first.flatMap({ minutes($0.start) }), let l = today.last.flatMap({ minutes($0.end) }), l > f {
            prog = min(1, max(0, Double(cur - f) / Double(l - f)))
        }
        let col = Theme.accent(accent)
        return Canvas { ctx, size in
            let n = 36
            let step = size.width / CGFloat(n)
            let r = min(step * 0.34, 4)
            var on = Path()
            var off = Path()
            for i in 0..<n {
                let rect = CGRect(x: (CGFloat(i) + 0.5) * step - r, y: size.height / 2 - r, width: r * 2, height: r * 2)
                if (Double(i) + 0.5) / Double(n) < prog { on.addEllipse(in: rect) } else { off.addEllipse(in: rect) }
            }
            ctx.fill(off, with: .color(Theme.text.opacity(0.18)))
            ctx.fill(on, with: .color(col))
        }
        .frame(height: 10)
    }

    // MARK: капли

    var pending: [Homework] {
        model.homework.filter { !model.isDone($0) }.sorted { $0.due < $1.due }
    }

    func abbr(_ s: String) -> String {
        String(s.replacingOccurrences(of: " ", with: "").prefix(3)).uppercased()
    }

    var drops: some View {
        let list = Array(pending.prefix(8))
        return VStack(alignment: .leading, spacing: 10) {
            Text("Капли · домашка")
                .font(.system(size: 16, weight: .bold, design: .rounded))
                .foregroundColor(Theme.text)
            if list.isEmpty {
                Text("Всё сделано")
                    .font(.system(size: 14)).foregroundColor(Theme.dim)
            } else {
                TimelineView(.periodic(from: Date(), by: 0.12)) { ctx in
                    dropField(list, ctx.date.timeIntervalSinceReferenceDate)
                }
                .frame(height: 150)
                if pending.count > 8 {
                    Button { openTab(1) } label: {
                        Text("ещё \(pending.count - 8)")
                            .font(.system(size: 13, weight: .semibold)).foregroundColor(Theme.dim)
                    }
                }
            }
        }
    }

    func dropField(_ list: [Homework], _ t: Double) -> some View {
        GeometryReader { g in
            let n = list.count
            let slot = g.size.width / CGFloat(n)
            ZStack(alignment: .topLeading) {
                ForEach(0..<n, id: \.self) { i in
                    let h = list[i]
                    let seed = Double(h.id.unicodeScalars.reduce(0) { ($0 + Int($1.value)) % 256 }) / 255.0
                    let r = min(slot * 0.5, 34) * CGFloat(0.78 + 0.34 * seed)
                    let cx = slot * (CGFloat(i) + 0.5)
                    let rest = g.size.height - r - CGFloat(i % 2) * min(r * 1.3, g.size.height - 2 * r)
                    let bob = CGFloat(sin(t / 0.7 + Double(i))) * 1.8
                    Button { model.toggleDone(h) } label: {
                        ZStack {
                            Circle().fill(Theme.text)
                            Text(abbr(h.subject))
                                .font(.system(size: max(9, r * 0.55), weight: .bold, design: .rounded))
                                .foregroundColor(Theme.bg)
                        }
                        .frame(width: r * 2, height: r * 2)
                        .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .position(x: cx, y: rest + bob)
                }
            }
        }
    }

    // MARK: завтра

    var tomorrow: some View {
        let d = D.add(Date(), days: 1)
        let list = model.lessons(on: d).filter { !$0.cancelled }
        return VStack(alignment: .leading, spacing: 8) {
            Text("Завтра")
                .font(.system(size: 16, weight: .bold, design: .rounded))
                .foregroundColor(Theme.text)
            if list.isEmpty {
                Text("уроков нет").font(.system(size: 14)).foregroundColor(Theme.dim)
            } else {
                ForEach(list) { l in
                    HStack {
                        Text(l.start).font(.system(size: 13, weight: .semibold, design: .rounded)).foregroundColor(Theme.dim)
                            .frame(width: 46, alignment: .leading)
                        Text(l.subject).font(.system(size: 14.5, weight: .medium, design: .rounded)).foregroundColor(Theme.text)
                        Spacer()
                        if !l.room.isEmpty {
                            Text(l.room).font(.system(size: 12)).foregroundColor(Theme.dim)
                        }
                    }
                }
            }
        }
    }

    // MARK: свежие оценки

    var fresh: some View {
        let list = Array(model.marks.sorted { $0.date > $1.date }.prefix(8))
        return VStack(alignment: .leading, spacing: 10) {
            Text("Свежие оценки")
                .font(.system(size: 16, weight: .bold, design: .rounded))
                .foregroundColor(Theme.text)
            if list.isEmpty {
                Text("оценок пока нет").font(.system(size: 14)).foregroundColor(Theme.dim)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(list) { m in
                            VStack(spacing: 4) {
                                MarkChip(value: m.value, weight: m.weight)
                                Text(abbr(m.subject))
                                    .font(.system(size: 10, weight: .semibold, design: .rounded))
                                    .foregroundColor(Theme.dim)
                            }
                        }
                    }
                }
            }
        }
    }
}
