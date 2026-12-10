import SwiftUI

struct SettingsView: View {
    @EnvironmentObject var model: AppModel
    @AppStorage("accent") private var accent = 0
    @AppStorage("mode") private var mode = 0
    @State private var confirmLogout = false
    @State private var confirmReset = false
    @State private var bells = false
    @Environment(\.presentationMode) private var presentation

    var body: some View {
        Nav {
            ZStack {
                VoidBackground()
                ScreenScroll {
                    VStack(spacing: 16) {
                        account
                        sync
                        look
                        schoolCard
                        assistantCard
                        bellsCard
                        edits
                        SourcesCard()
                        Text("Правки живут только на этом телефоне: в «Мою школу» они не отправляются. Обновление с сервера не затирает то, что ты поправил, и не воскрешает удалённое.")
                            .font(.system(size: 12.5))
                            .foregroundColor(Theme.dim)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(16)
                }
            }
            .navigationTitle("Настройки")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Готово") { presentation.wrappedValue.dismiss() }
                }
            }
        }
    }

    var account: some View {
        VStack(alignment: .leading, spacing: 6) {
            SectionLabel("Аккаунт")
            Text(model.session?.name ?? "—")
                .font(.system(size: 22, weight: .bold, design: .rounded))
                .foregroundColor(Theme.text)
            let sub = [model.session?.className ?? "", model.session?.school ?? ""].filter { !$0.isEmpty }.joined(separator: " · ")
            if !sub.isEmpty {
                Text(sub).font(.system(size: 13.5)).foregroundColor(Theme.dim)
            }
            Text(model.session?.serviceTitle ?? "Локальный режим")
                .font(.system(size: 12.5))
                .foregroundColor(Theme.dim)
            Button(model.session == nil ? "Закрыть локальный режим" : "Выйти из «\(model.session?.serviceTitle ?? "дневника")»", role: .destructive) { confirmLogout = true }
                .padding(.top, 6)
                .confirmationDialog("Выйти? Загруженные данные и правки поверх них сотрутся. Твои записи в локальном хранилище останутся.",
                                    isPresented: $confirmLogout, titleVisibility: .visible) {
                    Button("Выйти", role: .destructive) { model.logout() }
                }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(pad: 18)
    }

    var sync: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionLabel("Синхронизация")
            if let d = model.lastSync {
                Text("Обновлено " + d.formatted(date: .abbreviated, time: .shortened))
                    .font(.system(size: 14))
                    .foregroundColor(Theme.text)
            } else {
                Text("Ещё не обновлялось").font(.system(size: 14)).foregroundColor(Theme.dim)
            }
            if !model.status.isEmpty {
                Text(model.status).font(.system(size: 12.5)).foregroundColor(Theme.bad)
            }
            if model.session == nil {
                Text("Вход не выполнен, работает только локальное хранилище.").font(.system(size: 12.5)).foregroundColor(Theme.dim)
            } else if model.syncing {
                ProgressView()
            } else {
                PrimaryButton(title: "Обновить сейчас") { Task { await model.refresh() } }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(pad: 18)
    }

    var look: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionLabel("Оформление")
            Picker("", selection: $mode) {
                Text("Системная").tag(0)
                Text("Тёмная").tag(1)
                Text("Светлая").tag(2)
            }
            .pickerStyle(.segmented)
            HStack(spacing: 12) {
                ForEach(0..<Theme.accents.count, id: \.self) { i in
                    Button { accent = i } label: {
                        Circle()
                            .fill(Theme.accents[i].color)
                            .frame(width: 34, height: 34)
                            .overlay(Circle().stroke(Theme.text, lineWidth: accent == i ? 2.5 : 0).padding(-4))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.vertical, 4)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(pad: 18)
    }

    var schoolCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel("Учебный год и оценки")
            Text("\(GradeScale.current.name) · \(YearSystem.current.name.lowercased())")
                .font(.system(size: 15, weight: .semibold, design: .rounded)).foregroundColor(Theme.text)
            Text("Система оценок, четверти/триместры/модули, каникулы и свои выходные.")
                .font(.system(size: 12.5)).foregroundColor(Theme.dim)
            NavigationLink(destination: SchoolSettingsView(showsDone: false)) {
                Text("Настроить").font(.system(size: 15, weight: .semibold))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(pad: 18)
    }

    var assistantCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel("Ассистент")
            Text(AIConfig.key.isEmpty ? "Ключ не задан" : "\(AIConfig.model) · \(AIConfig.hostLabel)")
                .font(.system(size: 15, weight: .semibold, design: .rounded)).foregroundColor(Theme.text)
            Text("Отвечает по твоему расписанию, домашке и оценкам. Работает через API: OpenAI или любой совместимый сервис со своим ключом.")
                .font(.system(size: 12.5)).foregroundColor(Theme.dim)
            NavigationLink(destination: AIConfigView()) {
                Text("Адрес, ключ и модель").font(.system(size: 15, weight: .semibold))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(pad: 18)
    }

    var bellsCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionLabel("Звонки")
            Text("Время уроков по номерам, до \(Bells.maxCount) уроков. Номер выбирается при добавлении урока, время подставится само.")
                .font(.system(size: 12.5)).foregroundColor(Theme.dim)
            Button("Расписание звонков") { bells = true }
                .sheet(isPresented: $bells) { BellsView() }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(pad: 18)
    }

    var edits: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionLabel("Мои правки")
            Button("Сбросить все правки и перезагрузить") { confirmReset = true }
                .confirmationDialog("Правки поверх данных школы пропадут, данные загрузятся заново. Локальное хранилище не тронем.",
                                    isPresented: $confirmReset, titleVisibility: .visible) {
                    Button("Сбросить", role: .destructive) { model.resetEdits() }
                }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(pad: 18)
    }
}

/// Откуда показывать расписание, домашку и оценки. Живёт в настройках и один раз при первом входе.
struct SourcesCard: View {
    @EnvironmentObject var model: AppModel
    @State private var confirmClear = false
    var compact = false

    private let names = ["Расписание", "Домашка", "Оценки"]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionLabel("Откуда показывать")
            ForEach(0..<3, id: \.self) { i in
                VStack(alignment: .leading, spacing: 6) {
                    Text(names[i]).font(.system(size: 14, weight: .semibold)).foregroundColor(Theme.text)
                    Picker("", selection: Binding(get: { model.sources[i].rawValue }, set: { model.setSource(i, Source(rawValue: $0) ?? .both) })) {
                        Text("Локально").tag(0)
                        Text(model.session?.serviceTitle ?? "Онлайн").tag(1)
                        Text("Оба").tag(2)
                    }
                    .pickerStyle(.segmented)
                    .disabled(model.session == nil)
                }
            }
            Text("Локально — то, что ты записал сам. Импорт из школы его не трогает и не перезаписывает. «Оба» показывает вместе, одинаковая домашка не дублируется.")
                .font(.system(size: 12.5)).foregroundColor(Theme.dim)
            if !compact && model.localCount > 0 {
                Button("Очистить локальное хранилище (\(model.localCount))", role: .destructive) { confirmClear = true }
                    .font(.system(size: 14))
                    .confirmationDialog("Все записанные тобой вручную уроки, домашка и оценки пропадут.", isPresented: $confirmClear, titleVisibility: .visible) {
                        Button("Очистить", role: .destructive) { model.clearLocal() }
                    }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(pad: 18)
    }
}

struct SourcesSetupView: View {
    @EnvironmentObject var model: AppModel
    var body: some View {
        ZStack {
            VoidBackground()
            ScreenScroll {
                VStack(alignment: .leading, spacing: 16) {
                    Text("Откуда брать данные")
                        .font(.system(size: 26, weight: .bold, design: .rounded)).foregroundColor(Theme.text)
                    Text("Если ты уже вёл дневник вручную, выбери «Локально» или «Оба», тогда загрузка из школы ничего не затрёт. Передумать можно в настройках.")
                        .font(.system(size: 14)).foregroundColor(Theme.dim)
                    SourcesCard(compact: true)
                    SchoolQuickSetup()
                    PrimaryButton(title: "Готово") {
                        UserDefaults.standard.set(true, forKey: "yearSet")
                        model.finishSourcesSetup()
                    }
                }
                .padding(20)
            }
        }
    }
}
