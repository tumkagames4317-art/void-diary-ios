import SwiftUI

/// «Стена» — вкладка «сегодня»: статус урока, капли-домашка, неделя, завтра, свежие оценки.
struct WallView: View {
    @EnvironmentObject var model: AppModel
    var openSettings: () -> Void
    var openTab: (Int) -> Void

    var body: some View {
        Nav {
            ZStack {
                VoidBackground()
                ScrollView {
                    VStack(spacing: 14) {
                        header
                        TimelineView(.periodic(from: Date(), by: 30)) { ctx in
                            statusCard(ctx.date)
                        }
                        drops
                        week
                        tomorrow
                        fresh
                        if !model.status.isEmpty {
                            Text(model.status)
                                .font(.system(size: 12.5))
                                .foregroundColor(Theme.markColor(2))
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 6)
                        }
                    }
                    .padding(16)
                }
            }
            .navigationBarHidden(true)
        }
    }

    // MARK: шапка

    var header: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 2) {
                Text(D.dayLong.string(from: Date()).capitalizedFirst)
                    .font(.system(size: 26, weight: .bold, design: .rounded))
                    .foregroundColor(Theme.text)
                let sub = [model.session?.name ?? "", model.session?.className ?? ""].filter { !$0.isEmpty }.joined(separator: " · ")
                if !sub.isEmpty {
                    Text(sub).font(.system(size: 13.5)).foregroundColor(Theme.dim)
                }
            }
            Spacer()
            Button(action: openSettings) {
                Image(systemName: "gearshape.fill")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundColor(Theme.text)
                    .frame(width: 44, height: 44)
                    .glass(shape: Circle())
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: статус урока

    func minutes(_ s: String) -> Int? {
        let p = s.split(separator: ":")
        guard p.count >= 2, let h = Int(p[0]), let m = Int(p[1]) else { return nil }
        return h * 60 + m
    }

    func statusCard(_ now: Date) -> some View {
        let today = model.lessons(on: now).filter { !$0.cancelled }
        let c = D.cal.dateComponents([.hour, .minute], from: now)
        let cur = (c.hour ?? 0) * 60 + (c.minute ?? 0)
        var title = ""
        var sub = ""
        var left: String?
        if today.isEmpty {
            title = "Сегодня уроков нет"
            sub = "Можно выдохнуть"
        } else if let l = today.first(where: { (minutes($0.start) ?? 0) <= cur && cur < (minutes($0.end) ?? 0) }) {
            title = l.subject
            sub = [l.start + "–" + l.end, l.room].filter { !$0.isEmpty }.joined(separator: " · ")
            left = "до звонка \((minutes(l.end) ?? cur) - cur) мин"
        } else if let n = today.first(where: { (minutes($0.start) ?? 0) > cur }) {
            title = "Дальше: " + n.subject
            sub = [n.start + "–" + n.end, n.room].filter { !$0.isEmpty }.joined(separator: " · ")
            let d = (minutes(n.start) ?? cur) - cur
            left = d >= 60 ? "через \(d / 60) ч \(d % 60) мин" : "через \(d) мин"
        } else {
            title = "Уроки закончились"
            sub = "Сегодня было \(today.count) " + plural(today.count, "урок", "урока", "уроков")
        }
        return VStack(alignment: .leading, spacing: 8) {
            SectionLabel("Сейчас")
            Text(title)
                .font(.system(size: 24, weight: .bold, design: .rounded))
                .foregroundColor(Theme.text)
            if !sub.isEmpty {
                Text(sub).font(.system(size: 14)).foregroundColor(Theme.dim)
            }
            if let left = left {
                Text(left)
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .foregroundColor(Color.accentColor)
                    .padding(.horizontal, 12).padding(.vertical, 6)
                    .background(Capsule().fill(Color.accentColor.opacity(0.16)))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(pad: 18)
        .onTapGesture { openTab(2) }
    }

    func plural(_ n: Int, _ a: String, _ b: String, _ c: String) -> String {
        let m10 = n % 10
        let m100 = n % 100
        if m10 == 1 && m100 != 11 { return a }
        if m10 >= 2 && m10 <= 4 && (m100 < 10 || m100 >= 20) { return b }
        return c
    }

    // MARK: капли

    var pending: [Homework] {
        model.homework.filter { !model.isDone($0) }.sorted { $0.due < $1.due }
    }

    var drops: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                SectionLabel("Домашка")
                Text("\(pending.count) " + plural(pending.count, "задание", "задания", "заданий"))
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundColor(Theme.dim)
            }
            if pending.isEmpty {
                Text("Всё сделано").font(.system(size: 15, weight: .medium, design: .rounded)).foregroundColor(Theme.dim)
            } else {
                ForEach(pending.prefix(6)) { h in
                    Button { model.toggleDone(h) } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "circle")
                                .foregroundColor(Color.accentColor)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(h.subject).font(.system(size: 15, weight: .semibold, design: .rounded))
                                Text(h.text).font(.system(size: 12.5)).foregroundColor(Theme.dim).lineLimit(1)
                            }
                            Spacer()
                            Text(D.pretty(h.due))
                                .font(.system(size: 12, weight: .semibold, design: .rounded))
                                .foregroundColor(h.due < D.str(Date()) ? Theme.markColor(2) : Theme.dim)
                        }
                        .foregroundColor(Theme.text)
                        .padding(.horizontal, 14).padding(.vertical, 10)
                        .glass(shape: Capsule())
                    }
                    .buttonStyle(.plain)
                }
                if pending.count > 6 {
                    Button { openTab(1) } label: {
                        Text("Ещё \(pending.count - 6)").font(.system(size: 13, weight: .semibold)).foregroundColor(Color.accentColor)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(pad: 16)
    }

    // MARK: неделя

    var week: some View {
        let mon = D.monday(Date())
        let todayKey = D.str(Date())
        return VStack(alignment: .leading, spacing: 10) {
            SectionLabel("Неделя")
            HStack(spacing: 6) {
                ForEach(0..<7, id: \.self) { i in
                    let d = D.add(mon, days: i)
                    let n = model.lessons(on: d).filter { !$0.cancelled }.count
                    let isToday = D.str(d) == todayKey
                    VStack(spacing: 4) {
                        Text(D.dayShort.string(from: d).capitalizedFirst)
                            .font(.system(size: 11, weight: .semibold, design: .rounded))
                            .foregroundColor(isToday ? Theme.bg : Theme.dim)
                        Text(D.dayNum.string(from: d))
                            .font(.system(size: 16, weight: .bold, design: .rounded))
                            .foregroundColor(isToday ? Theme.bg : Theme.text)
                        Text(n == 0 ? "·" : "\(n)")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundColor(isToday ? Theme.bg.opacity(0.8) : Theme.dim)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .background(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(isToday ? Color.accentColor : Color.clear)
                    )
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(pad: 14)
        .onTapGesture { openTab(2) }
    }

    // MARK: завтра

    var tomorrow: some View {
        let d = D.add(Date(), days: 1)
        let list = model.lessons(on: d).filter { !$0.cancelled }
        return VStack(alignment: .leading, spacing: 8) {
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
        .glassCard(pad: 16)
        .onTapGesture { openTab(2) }
    }

    // MARK: свежие оценки

    var fresh: some View {
        let list = Array(model.marks.sorted { $0.date > $1.date }.prefix(6))
        return VStack(alignment: .leading, spacing: 10) {
            SectionLabel("Свежие оценки")
            if list.isEmpty {
                Text("Оценок пока нет").font(.system(size: 15, weight: .medium, design: .rounded)).foregroundColor(Theme.dim)
            } else {
                ForEach(list) { m in
                    HStack(spacing: 12) {
                        MarkChip(value: m.value, weight: m.weight)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(m.subject).font(.system(size: 15, weight: .semibold, design: .rounded)).foregroundColor(Theme.text)
                            Text(D.pretty(m.date)).font(.system(size: 12)).foregroundColor(Theme.dim)
                        }
                        Spacer()
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(pad: 16)
        .onTapGesture { openTab(3) }
    }
}

extension String {
    var capitalizedFirst: String {
        guard let f = first else { return self }
        return String(f).uppercased() + dropFirst()
    }
}
