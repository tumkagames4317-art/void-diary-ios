import SwiftUI

struct HomeworkView: View {
    @EnvironmentObject var model: AppModel
    @State private var showDone = false
    @State private var editing: Homework?

    private var items: [Homework] {
        model.homework
            .filter { model.isDone($0) == showDone }
            .sorted { showDone ? $0.due > $1.due : $0.due < $1.due }
    }

    private var groups: [(String, [Homework])] {
        var order: [String] = []
        var map: [String: [Homework]] = [:]
        for h in items {
            if map[h.due] == nil { order.append(h.due) }
            map[h.due, default: []].append(h)
        }
        return order.map { ($0, map[$0] ?? []) }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                VoidBackground()
                ScrollView {
                    VStack(spacing: 16) {
                        Picker("", selection: $showDone) {
                            Text("Актуальные").tag(false)
                            Text("Сделано").tag(true)
                        }
                        .pickerStyle(.segmented)
                        if items.isEmpty {
                            Text(showDone ? "Пока ничего не отмечено" : "Домашки нет — подозрительно хорошо")
                                .font(.system(size: 15, weight: .medium, design: .rounded))
                                .foregroundColor(Theme.dim)
                                .frame(maxWidth: .infinity)
                                .card()
                        }
                        ForEach(groups, id: \.0) { g in
                            VStack(spacing: 8) {
                                SectionLabel(label(g.0))
                                ForEach(g.1) { h in row(h) }
                            }
                        }
                    }
                    .padding(16)
                }
                .refreshable { await model.refresh() }
            }
            .navigationTitle("Домашка")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        editing = Homework(id: "C|" + UUID().uuidString, subject: "", text: "",
                                           due: D.str(D.add(Date(), days: 1)), done: false, custom: true, edited: false)
                    } label: { Image(systemName: "plus") }
                }
            }
            .sheet(item: $editing) { h in HomeworkEditor(hw: h) }
        }
    }

    func label(_ due: String) -> String {
        guard let d = D.date(due) else { return due }
        let today = D.str(Date())
        if due == today { return "Сегодня" }
        if due == D.str(D.add(Date(), days: 1)) { return "Завтра" }
        return D.dayLong.string(from: d)
    }

    func row(_ h: Homework) -> some View {
        let done = model.isDone(h)
        return HStack(alignment: .top, spacing: 12) {
            Button { model.toggleDone(h) } label: {
                Image(systemName: done ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 24))
                    .foregroundColor(done ? Color.accentColor : Theme.dim)
            }
            .buttonStyle(.plain)
            Button { editing = h } label: {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(h.subject.isEmpty ? "Предмет" : h.subject)
                            .font(.system(size: 13, weight: .semibold, design: .rounded))
                            .foregroundColor(Color.accentColor)
                        if h.custom || h.edited {
                            Image(systemName: "pencil").font(.system(size: 10)).foregroundColor(Theme.dim)
                        }
                    }
                    Text(h.text)
                        .font(.system(size: 15.5))
                        .foregroundColor(Theme.text)
                        .strikethrough(done)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .buttonStyle(.plain)
        }
        .card(pad: 14)
        .opacity(done ? 0.6 : 1)
    }
}

struct HomeworkEditor: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State var hw: Homework
    @State private var due = Date()
    private let isNew: Bool

    init(hw: Homework) {
        _hw = State(initialValue: hw)
        isNew = hw.custom && hw.text.isEmpty
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Предмет") {
                    TextField("Название", text: $hw.subject)
                    if !model.subjects.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack {
                                ForEach(model.subjects, id: \.self) { s in
                                    Button(s) { hw.subject = s }
                                        .font(.system(size: 13, weight: .medium))
                                        .buttonStyle(.bordered)
                                }
                            }
                        }
                    }
                }
                Section("Задание") {
                    TextEditor(text: $hw.text).frame(minHeight: 110)
                    DatePicker("К какому дню", selection: $due, displayedComponents: .date)
                }
                if !isNew {
                    Section {
                        Button("Удалить", role: .destructive) {
                            model.delete(homework: hw)
                            dismiss()
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(VoidBackground())
            .navigationTitle(isNew ? "Новое задание" : "Задание")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Отмена") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Готово") {
                        var h = hw
                        h.due = D.str(due)
                        if h.subject.trimmingCharacters(in: .whitespaces).isEmpty { h.subject = "Предмет" }
                        model.save(homework: h)
                        dismiss()
                    }
                    .disabled(hw.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .onAppear { due = D.date(hw.due) ?? Date() }
        }
    }
}
