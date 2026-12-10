import SwiftUI

struct SubjectSummary: Identifiable {
    var id: String { name }
    var name: String
    var marks: [Mark]
    var average: Double? { weightedAverage(marks) }
}

struct GradesView: View {
    @EnvironmentObject var model: AppModel
    @AppStorage("gradeScale") private var scaleRaw = 0
    @AppStorage("yearSystem") private var systemRaw = 0
    @State private var adding = false
    /// -1 — текущий период, 0 — весь год, 1… — период по порядку
    @State private var period = -1

    private var periods: [Period] { SchoolYear.periods(SchoolYear.schoolYear()) }

    private var selected: Int {
        if period >= 0 { return min(period, periods.count) }
        let t = D.str(Date())
        if let i = periods.firstIndex(where: { $0.from <= t && t <= $0.to }) { return i + 1 }
        return 0
    }

    private var shown: [Mark] {
        let i = selected
        guard i > 0, i <= periods.count else { return model.marks }
        let p = periods[i - 1]
        let to = i == periods.count ? D.str(SchoolYear.day(SchoolYear.schoolYear() + 1, 8, 31)) : p.to
        return model.marks.filter { $0.date >= p.from && $0.date <= to }
    }

    private var summaries: [SubjectSummary] {
        var map: [String: [Mark]] = [:]
        for m in shown { map[m.subject, default: []].append(m) }
        return map.keys.sorted().map { k in
            SubjectSummary(name: k, marks: (map[k] ?? []).sorted { $0.date < $1.date })
        }
    }

    var body: some View {
        Nav {
            ZStack {
                VoidBackground()
                ScreenScroll {
                    LazyVStack(spacing: 14) {
                        periodChips
                        overall
                        if model.marks.isEmpty {
                            Text("Оценок пока нет. Потяни вниз, чтобы обновить, или добавь свою кнопкой «+».")
                                .font(.system(size: 14))
                                .foregroundColor(Theme.dim)
                                .multilineTextAlignment(.center)
                                .frame(maxWidth: .infinity)
                                .card()
                        }
                        ForEach(summaries) { s in
                            NavigationLink(destination: SubjectMarksView(subject: s.name)) { subjectRow(s) }
                                .buttonStyle(.plain)
                        }
                    }
                    .padding(16)
                }
                .refreshable { await model.refresh() }
            }
            .navigationTitle("Оценки")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button { adding = true } label: { Image(systemName: "plus") }
                }
            }
            .sheet(isPresented: $adding) {
                MarkEditor(mark: Mark(id: "C|" + UUID().uuidString, subject: "", value: GradeScale.current.quick[0], weight: 1,
                                      date: D.str(Date()), note: "", custom: true, edited: false))
            }
        }
    }

    var periodChips: some View {
        let names = ["Весь год"] + periods.map { $0.name }
        let sel = selected
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(names.indices, id: \.self) { i in
                    Button { period = i } label: {
                        Text(names[i])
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
        .id("\(scaleRaw)-\(systemRaw)")
    }

    var overall: some View {
        let avg = weightedAverage(shown)
        let scale = GradeScale(rawValue: scaleRaw) ?? .five
        return VStack(alignment: .leading, spacing: 4) {
            SectionLabel("Средний балл")
            HStack(alignment: .center) {
                Text(fmtAvg(avg))
                    .font(.system(size: 54, weight: .bold, design: .rounded))
                    .foregroundColor(Theme.markColor(avg))
                Spacer()
                if let a = avg {
                    VStack(spacing: 2) {
                        Text(scale.label(scale.forecast(a)))
                            .font(.system(size: 24, weight: .bold, design: .rounded))
                            .foregroundColor(Theme.bg)
                            .frame(width: 54, height: 54)
                            .background(Circle().fill(Theme.markColor(Double(scale.forecast(a)))))
                        Text("итог").font(.system(size: 11, weight: .medium)).foregroundColor(Theme.dim)
                    }
                }
            }
            Text("\(shown.count) оценок · \(summaries.count) предметов · \(scale.name.lowercased())")
                .font(.system(size: 13))
                .foregroundColor(Theme.dim)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(pad: 18)
    }

    func subjectRow(_ s: SubjectSummary) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(s.name)
                    .font(.system(size: 17, weight: .semibold, design: .rounded))
                    .foregroundColor(Theme.text)
                Spacer()
                Text(fmtAvg(s.average))
                    .font(.system(size: 20, weight: .bold, design: .rounded))
                    .foregroundColor(Theme.markColor(s.average))
                if let a = s.average {
                    let f = GradeScale.current.forecast(a)
                    Text(GradeScale.current.label(f))
                        .font(.system(size: 14, weight: .bold, design: .rounded))
                        .foregroundColor(Theme.bg)
                        .frame(minWidth: 30, minHeight: 30)
                        .padding(.horizontal, f >= 100 ? 4 : 0)
                        .background(Capsule().fill(Theme.markColor(Double(f))))
                }
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(s.marks.suffix(12)) { m in MarkChip(value: m.value, weight: m.weight) }
                }
            }
        }
        .card(pad: 14)
    }
}

struct SubjectMarksView: View {
    @EnvironmentObject var model: AppModel
    let subject: String
    @State private var editing: Mark?

    private var marks: [Mark] {
        model.marks.filter { $0.subject == subject }.sorted { $0.date > $1.date }
    }

    var body: some View {
        ZStack {
            VoidBackground()
            ScreenScroll {
                VStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 4) {
                        SectionLabel("Средний балл")
                        Text(fmtAvg(weightedAverage(marks)))
                            .font(.system(size: 44, weight: .bold, design: .rounded))
                            .foregroundColor(Theme.markColor(weightedAverage(marks)))
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .card(pad: 18)
                    ForEach(marks) { m in
                        Button { editing = m } label: {
                            HStack(spacing: 12) {
                                MarkChip(value: m.value, weight: m.weight)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(D.pretty(m.date))
                                        .font(.system(size: 15, weight: .semibold, design: .rounded))
                                    if !m.note.isEmpty {
                                        Text(m.note).font(.system(size: 12.5)).foregroundColor(Theme.dim)
                                    }
                                }
                                Spacer()
                                if m.custom || m.edited {
                                    Image(systemName: "pencil").font(.system(size: 11)).foregroundColor(Theme.dim)
                                }
                            }
                            .foregroundColor(Theme.text)
                            .card(pad: 12)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(16)
            }
        }
        .navigationTitle(subject)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button {
                    editing = Mark(id: "C|" + UUID().uuidString, subject: subject, value: GradeScale.current.quick[0], weight: 1,
                                   date: D.str(Date()), note: "", custom: true, edited: false)
                } label: { Image(systemName: "plus") }
            }
        }
        .sheet(item: $editing) { m in MarkEditor(mark: m) }
    }
}

struct MarkEditor: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State var mark: Mark
    @State private var date = Date()
    private var isNew: Bool { !model.marks.contains { $0.id == mark.id } }

    init(mark: Mark) {
        _mark = State(initialValue: mark)
    }

    var body: some View {
        Nav {
            Form {
                Section("Предмет") {
                    TextField("Название", text: $mark.subject)
                    if !model.subjects.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack {
                                ForEach(model.subjects, id: \.self) { s in
                                    Button(s) { mark.subject = s }
                                        .font(.system(size: 13, weight: .medium))
                                        .buttonStyle(.bordered)
                                }
                            }
                        }
                    }
                }
                Section("Оценка") {
                    let quick = GradeScale.current.quick
                    HStack(spacing: 6) {
                        ForEach(quick, id: \.self) { v in
                            Button { mark.value = v } label: {
                                Text(v)
                                    .font(.system(size: quick.count > 5 || v.count > 2 ? 15 : 20, weight: .bold, design: .rounded))
                                    .minimumScaleFactor(0.6)
                                    .lineLimit(1)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 10)
                                    .background(RoundedRectangle(cornerRadius: 12).fill(mark.value == v ? Color.accentColor : Color.clear))
                                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(Theme.line, lineWidth: 1))
                                    .foregroundColor(mark.value == v ? Theme.bg : Theme.text)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    TextField("Или своё значение (например 4+)", text: $mark.value)
                    Stepper("Вес: \(mark.weight)", value: $mark.weight, in: 1...10)
                    DatePicker("Дата", selection: $date, displayedComponents: .date)
                    TextField("Заметка", text: $mark.note)
                }
                if !isNew {
                    Section {
                        Button("Удалить оценку", role: .destructive) {
                            model.delete(mark: mark)
                            dismiss()
                        }
                    }
                }
            }
            .hideFormBackground()
            .background(VoidBackground())
            .navigationTitle(isNew ? "Новая оценка" : "Оценка")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Отмена") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Готово") {
                        var m = mark
                        m.date = D.str(date)
                        if m.subject.trimmingCharacters(in: .whitespaces).isEmpty { m.subject = "Предмет" }
                        model.save(mark: m)
                        dismiss()
                    }
                    .disabled(mark.value.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .onAppear { date = D.date(mark.date) ?? Date() }
        }
    }
}
