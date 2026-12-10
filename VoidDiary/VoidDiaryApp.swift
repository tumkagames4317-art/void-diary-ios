import SwiftUI

@main
struct VoidDiaryApp: App {
    @StateObject private var model = AppModel()
    @AppStorage("accent") private var accent = 0
    @AppStorage("mode") private var mode = 0
    @Environment(\.scenePhase) private var phase

    init() {
        UITableView.appearance().backgroundColor = .clear
        UITextView.appearance().backgroundColor = .clear
    }

    private var scheme: ColorScheme? {
        switch mode {
        case 1: return .dark
        case 2: return .light
        default: return nil
        }
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(model)
                .onAppear { Demo.fill(model) }
                .tint(Theme.accent(accent))
                .preferredColorScheme(scheme)
                .onChange(of: phase) { p in
                    if p == .active && model.session != nil { model.refreshIfStale() }
                }
        }
    }
}

struct RootView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        Group {
            if model.session == nil && !model.localOnly {
                WelcomeView()
            } else {
                MainTabs()
            }
        }
        .background(VoidBackground())
    }
}

struct MainTabs: View {
    @EnvironmentObject var model: AppModel
    @State private var tab = Demo.startTab
    @State private var settings = false

    var body: some View {
        TabView(selection: $tab) {
            WallView(openSettings: { settings = true }, openTab: { tab = $0 })
                .tabItem { Label("Стена", systemImage: "circle.grid.3x3.fill") }
                .tag(0)
            HomeworkView()
                .tabItem { Label("ДЗ", systemImage: "checklist") }
                .tag(1)
            ScheduleView()
                .tabItem { Label("Уроки", systemImage: "calendar") }
                .tag(2)
            GradesView()
                .tabItem { Label("Оценки", systemImage: "chart.bar.fill") }
                .tag(3)
        }
        .sheet(isPresented: $settings) {
            SettingsView().environmentObject(model)
        }
        .sheet(isPresented: Binding(get: { !model.sourcesAsked }, set: { _ in })) {
            SourcesSetupView().environmentObject(model).interactiveDismissDisabled()
        }
        .onAppear { model.refreshIfStale() }
    }
}

enum WelcomeSheet: String, Identifiable {
    case epgu, netRegion, netLogin
    var id: String { rawValue }
}

struct WelcomeView: View {
    @EnvironmentObject var model: AppModel
    @State private var sheet: WelcomeSheet?
    @State private var netBase = ""
    @State private var busy = false
    @State private var error = ""

    var body: some View {
        ZStack {
            VoidBackground()
            VStack(alignment: .leading, spacing: 22) {
                Spacer()
                Text("Void\nDiary")
                    .font(.system(size: 54, weight: .bold, design: .rounded))
                    .foregroundColor(Theme.text)
                Text("Расписание, домашка и оценки из твоего электронного дневника. Всё можно поправить прямо здесь.")
                    .font(.system(size: 16, weight: .regular, design: .rounded))
                    .foregroundColor(Theme.dim)
                SectionLabel("Откуда брать данные")
                VStack(spacing: 10) {
                    sourceCard("Моя школа", "Все регионы, вход через Госуслуги") { sheet = .epgu }
                    sourceCard("Сетевой город", "Образование: свой регион и вход на настоящем сайте") { sheet = .netRegion }
                }
                if !error.isEmpty {
                    Text(error).font(.system(size: 13)).foregroundColor(Theme.markColor(2))
                }
                Button("Без входа, только локально") { model.enterLocalOnly() }
                    .font(.system(size: 14))
                    .foregroundColor(Theme.dim)
                    .frame(maxWidth: .infinity)
                if busy { ProgressView().frame(maxWidth: .infinity) }
                Spacer().frame(height: 8)
            }
            .padding(24)
        }
        .sheet(item: $sheet) { s in
            switch s {
            case .epgu:
                EpguLoginView(onDone: { b, url in
                    sheet = nil
                    finishEpgu(b, url)
                }, onCancel: { sheet = nil })
            case .netRegion:
                NetRegionView(onPick: { url in
                    netBase = url
                    sheet = nil
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { sheet = .netLogin }
                }, onCancel: { sheet = nil })
            case .netLogin:
                NetLoginView(base: netBase, onDone: { r in
                    sheet = nil
                    finishNet(r)
                }, onCancel: { sheet = nil })
            }
        }
    }

    func sourceCard(_ title: String, _ hint: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.system(size: 18, weight: .semibold, design: .rounded))
                    Text(hint).font(.system(size: 12.5)).foregroundColor(Theme.dim)
                        .multilineTextAlignment(.leading)
                }
                Spacer()
                Image(systemName: "chevron.right").foregroundColor(Theme.dim)
            }
            .foregroundColor(Theme.text)
            .card(pad: 16)
        }
        .disabled(busy)
    }

    func finishEpgu(_ b: EpguBegin, _ url: URL) {
        busy = true
        error = ""
        Task {
            do {
                let s = try await EpguApi.login(b, callback: url)
                model.setSession(s)
                busy = false
                await model.refresh()
            } catch {
                busy = false
                self.error = error.localizedDescription
            }
        }
    }

    func finishNet(_ r: NetLogin) {
        busy = true
        error = ""
        var s = Session(token: "", refresh: nil, profileId: 0, studentId: 0,
                        personGuid: "", name: "", className: "", school: NetSchool.name(for: r.base))
        s.kind = "net"
        s.netBase = r.base
        s.netAt = r.at
        s.netCookies = r.cookies
        s.netStudent = r.studentId
        s.netYear = r.yearId
        Task {
            do {
                let api = NetApi(session: s)
                try await api.resolve()
                model.setSession(api.session)
                busy = false
                await model.refresh()
            } catch {
                busy = false
                self.error = error.localizedDescription
            }
        }
    }
}
