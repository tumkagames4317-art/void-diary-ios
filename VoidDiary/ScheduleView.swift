import SwiftUI

struct ScheduleView: View {
    @EnvironmentObject var model: AppModel
    @State private var day = Date()
    @State private var editing: Lesson?

    private var week: [Date] {
        let m = D.monday(day)
        return (0..<7).map { D.add(m, days: $0) }
    }

    var body: some View {
        Nav {
            ZStack {
                VoidBackground()
                ScreenScroll {
                    LazyVStack(spacing: 16) {
                        weekStrip
                        let items = model.lessons(on: day)
                        if items.isEmpty {
                            VStack(spacing: 6) {
                                Text("Уроков нет")
                                    .font(.system(size: 18, weight: .semibold, design: .rounded))
                                Text("Выходной или расписание ещё не подгрузилось. Потяни вниз, чтобы обновить, или добавь урок кнопкой «+».")
                                    .font(.system(size: 13.5))
                                    .foregroundColor(Theme.dim)
                                    .multilineTextAlignment(.center)
                            }
                            .foregroundColor(Theme.text)
                            .frame(maxWidth: .infinity)
                            .card()
                        } else {
                            ForEach(items) { l in
                                Button { editing = l } label: { lessonRow(l) }
                                    .buttonStyle(.plain)
                            }
                        }
                        if !model.status.isEmpty {
                            Text(model.status)
                                .font(.system(size: 12))
                                .foregroundColor(Theme.dim)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    .padding(16)
                }
                .refreshable { await model.refresh() }
            }
            .navigationTitle(D.dayLong.string(from: day).capitalized)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button { Task { await model.refresh() } } label: { Image(systemName: "arrow.clockwise") }
                        .disabled(model.syncing)
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        editing = Lesson(id: "C|" + UUID().uuidString, date: D.str(day), start: "08:30", end: "09:15",
                                         subject: "", room: "", teacher: "", cancelled: false, custom: true, edited: false)
                    } label: { Image(systemName: "plus") }
                }
            }
            .sheet(item: $editing) { l in
                LessonEditor(lesson: l)
            }
        }
    }

    var weekStrip: some View {
        HStack(spacing: 6) {
            Button { day = D.add(day, days: -7) } label: {
                Image(systemName: "chevron.left").frame(width: 22, height: 44)
            }
            ForEach(week, id: \.self) { d in
                let sel = D.str(d) == D.str(day)
                Button { day = d } label: {
                    VStack(spacing: 3) {
                        Text(D.dayShort.string(from: d).uppercased())
                            .font(.system(size: 10, weight: .semibold))
                        Text(D.dayNum.string(from: d))
                            .font(.system(size: 17, weight: .bold, design: .rounded))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .foregroundColor(sel ? Theme.bg : Theme.text)
                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(sel ? Color.accentColor : Color.clear))
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(sel ? Color.clear : Theme.line, lineWidth: 1))
                }
            }
            Button { day = D.add(day, days: 7) } label: {
                Image(systemName: "chevron.right").frame(width: 22, height: 44)
            }
        }
        .foregroundColor(Theme.text)
    }

    func subtitle(_ l: Lesson) -> String {
        var sub: [String] = []
        if let n = l.num { sub.append("\(n) урок") }
        if !l.room.isEmpty { sub.append(l.room.lowercased().hasPrefix("каб") ? l.room : "каб. " + l.room) }
        if !l.teacher.isEmpty { sub.append(l.teacher) }
        if l.cancelled { sub.append("отменён") }
        return sub.joined(separator: " · ")
    }

    func lessonRow(_ l: Lesson) -> some View {
        HStack(alignment: .top, spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text(l.start).font(.system(size: 16, weight: .bold, design: .rounded))
                Text(l.end).font(.system(size: 12)).foregroundColor(Theme.dim)
            }
            .frame(width: 48, alignment: .leading)
            Rectangle().fill(l.cancelled ? Theme.bad : Color.accentColor).frame(width: 2)
            VStack(alignment: .leading, spacing: 4) {
                Text(l.subject.isEmpty ? "Без названия" : l.subject)
                    .font(.system(size: 17, weight: .semibold, design: .rounded))
                    .strikethrough(l.cancelled)
                if !subtitle(l).isEmpty {
                    Text(subtitle(l))
                        .font(.system(size: 13))
                        .foregroundColor(Theme.dim)
                }
            }
            Spacer(minLength: 0)
            if l.custom || l.edited {
                Image(systemName: "pencil").font(.system(size: 11)).foregroundColor(Theme.dim)
            }
        }
        .foregroundColor(Theme.text)
        .card(pad: 14)
    }
}

struct LessonEditor: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State var lesson: Lesson
    @State private var start = Date()
    @State private var end = Date()
    @State private var day = Date()
    @State private var num = 0
    private let isNew: Bool

    init(lesson: Lesson) {
        _lesson = State(initialValue: lesson)
        isNew = lesson.subject.isEmpty && lesson.custom
    }

    var body: some View {
        Nav {
            Form {
                Section("Предмет") {
                    TextField("Название", text: $lesson.subject)
                    TextField("Кабинет", text: $lesson.room)
                    TextField("Учитель", text: $lesson.teacher)
                }
                Section("Когда") {
                    DatePicker("День", selection: $day, displayedComponents: .date)
                    Stepper(value: $num, in: 0...Bells.maxCount) {
                        Text(num == 0 ? "Номер урока: не указан" : "Урок № \(num)")
                    }
                    .onChange(of: num) { n in
                        if n > 0 {
                            let b = Bells.time(n)
                            start = D.time(b.0)
                            end = D.time(b.1)
                        }
                    }
                    DatePicker("Начало", selection: $start, displayedComponents: .hourAndMinute)
                    DatePicker("Конец", selection: $end, displayedComponents: .hourAndMinute)
                    Toggle("Урок отменён", isOn: $lesson.cancelled)
                }
                if !isNew {
                    Section {
                        Button("Удалить урок", role: .destructive) {
                            model.delete(lesson: lesson)
                            dismiss()
                        }
                    }
                }
            }
            .hideFormBackground()
            .background(VoidBackground())
            .navigationTitle(isNew ? "Новый урок" : "Урок")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Отмена") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Готово") {
                        var l = lesson
                        l.start = D.time(start)
                        l.end = D.time(end)
                        l.date = D.str(day)
                        l.num = num == 0 ? nil : num
                        if l.subject.trimmingCharacters(in: .whitespaces).isEmpty { l.subject = "Урок" }
                        model.save(lesson: l)
                        dismiss()
                    }
                }
            }
            .onAppear {
                start = D.time(lesson.start)
                end = D.time(lesson.end)
                day = D.date(lesson.date) ?? Date()
                num = lesson.num ?? 0
            }
        }
    }
}

/// Звонки: время начала и конца каждого урока, можно добавить до 12.
struct BellsView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var rows: [(Date, Date)] = []

    var body: some View {
        Nav {
            Form {
                Section("Расписание звонков") {
                    ForEach(rows.indices, id: \.self) { i in
                        HStack {
                            Text("\(i + 1)").font(.system(size: 17, weight: .bold, design: .rounded)).frame(width: 28, alignment: .leading)
                            DatePicker("", selection: Binding(get: { rows[i].0 }, set: { rows[i].0 = $0 }), displayedComponents: .hourAndMinute).labelsHidden()
                            Text("–")
                            DatePicker("", selection: Binding(get: { rows[i].1 }, set: { rows[i].1 = $0 }), displayedComponents: .hourAndMinute).labelsHidden()
                        }
                    }
                }
                Section {
                    Button("+ урок") {
                        guard rows.count < Bells.maxCount else { return }
                        let last = rows.last?.1 ?? D.time("08:20")
                        let s = D.add10(last)
                        rows.append((s, s.addingTimeInterval(45 * 60)))
                    }
                    .disabled(rows.count >= Bells.maxCount)
                    Button("− последний", role: .destructive) {
                        if rows.count > 1 { rows.removeLast() }
                    }
                    .disabled(rows.count <= 1)
                }
            }
            .hideFormBackground()
            .background(VoidBackground())
            .navigationTitle("Звонки")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Отмена") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Готово") {
                        Bells.all = rows.map { (D.time($0.0), D.time($0.1)) }
                        dismiss()
                    }
                }
            }
            .onAppear {
                rows = Bells.all.map { (D.time($0.0), D.time($0.1)) }
            }
        }
    }
}
