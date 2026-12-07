import SwiftUI

struct SubjectSummary: Identifiable {
    var id: String { name }
    var name: String
    var marks: [Mark]
    var average: Double? { weightedAverage(marks) }
}

struct GradesView: View {
    @EnvironmentObject var model: AppModel
    @State private var adding = false

    private var summaries: [SubjectSummary] {
        var map: [String: [Mark]] = [:]
        for m in model.marks { map[m.subject, default: []].append(m) }
        return map.keys.sorted().map { k in
            SubjectSummary(name: k, marks: (map[k] ?? []).sorted { $0.date < $1.date })
        }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                VoidBackground()
                ScrollView {
                    VStack(spacing: 14) {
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
                            NavigationLink(value: s.name) { subjectRow(s) }
                                .buttonStyle(.plain)
                        }
                    }
                    .padding(16)
                }
                .refreshable { await model.refresh() }
            }
            .navigationTitle("Оценки")
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: String.self) { name in
                SubjectMarksView(subject: name)
            }
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button { adding = true } label: { Image(systemName: "plus") }
                }
            }
            .sheet(isPresented: $adding) {
                MarkEditor(mark: Mark(id: "C|" + UUID().uuidString, subject: "", value: "5", weight: 1,
                                      date: D.str(Date()), note: "", custom: true, edited: false))
            }
        }
    }

    var overall: some View {
        let avg = weightedAverage(model.marks)
        return VStack(alignment: .leading, spacing: 4) {
            SectionLabel("Средний балл")
            Text(fmtAvg(avg))
                .font(.system(size: 54, weight: .bold, design: .rounded))
                .foregroundColor(Theme.markColor(avg))
            Text("\(model.marks.count) оценок · \(summaries.count) предметов")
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
            ScrollView {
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
                    editing = Mark(id: "C|" + UUID().uuidString, subject: subject, value: "5", weight: 1,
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
        NavigationStack {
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
                    HStack(spacing: 8) {
                        ForEach(["5", "4", "3", "2"], id: \.self) { v in
                            Button { mark.value = v } label: {
                                Text(v)
                                    .font(.system(size: 20, weight: .bold, design: .rounded))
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
            .scrollContentBackground(.hidden)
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
