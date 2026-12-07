import SwiftUI

struct SettingsView: View {
    @EnvironmentObject var model: AppModel
    @AppStorage("accent") private var accent = 0
    @AppStorage("mode") private var mode = 0
    @State private var confirmLogout = false
    @State private var confirmReset = false
    @Environment(\.presentationMode) private var presentation

    var body: some View {
        Nav {
            ZStack {
                VoidBackground()
                ScrollView {
                    VStack(spacing: 16) {
                        account
                        sync
                        look
                        edits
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
            Text(model.session?.serviceTitle ?? "")
                .font(.system(size: 12.5))
                .foregroundColor(Theme.dim)
            Button("Выйти из «\(model.session?.serviceTitle ?? "дневника")»", role: .destructive) { confirmLogout = true }
                .padding(.top, 6)
                .confirmationDialog("Выйти? Локальные данные и правки на телефоне сотрутся.",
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
                Text(model.status).font(.system(size: 12.5)).foregroundColor(Theme.markColor(2))
            }
            if model.syncing {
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

    var edits: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionLabel("Мои правки")
            Button("Сбросить все правки и перезагрузить") { confirmReset = true }
                .confirmationDialog("Все твои правки, добавленные уроки, домашка и оценки пропадут, данные загрузятся заново.",
                                    isPresented: $confirmReset, titleVisibility: .visible) {
                    Button("Сбросить", role: .destructive) { model.resetEdits() }
                }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(pad: 18)
    }
}
