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
            if model.session == nil {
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

    var body: some View {
        TabView {
            ScheduleView()
                .tabItem { Label("Уроки", systemImage: "calendar") }
            HomeworkView()
                .tabItem { Label("Домашка", systemImage: "checklist") }
            GradesView()
                .tabItem { Label("Оценки", systemImage: "chart.bar") }
            SettingsView()
                .tabItem { Label("Ещё", systemImage: "ellipsis") }
        }
        .onAppear { model.refreshIfStale() }
    }
}

struct WelcomeView: View {
    @EnvironmentObject var model: AppModel
    @State private var region: Region = .mosreg
    @State private var showLogin = false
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
                Text("Расписание, домашка и оценки из «Моей школы». Всё можно поправить прямо здесь.")
                    .font(.system(size: 16, weight: .regular, design: .rounded))
                    .foregroundColor(Theme.dim)
                SectionLabel("Регион")
                VStack(spacing: 10) {
                    ForEach(Region.allCases) { r in
                        Button { region = r } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(r.title).font(.system(size: 17, weight: .semibold, design: .rounded))
                                    Text(r.hint).font(.system(size: 12.5)).foregroundColor(Theme.dim)
                                }
                                Spacer()
                                Image(systemName: region == r ? "largecircle.fill.circle" : "circle")
                                    .foregroundColor(region == r ? Color.accentColor : Theme.dim)
                            }
                            .foregroundColor(Theme.text)
                            .card(pad: 14)
                        }
                    }
                }
                if !error.isEmpty {
                    Text(error).font(.system(size: 13)).foregroundColor(Theme.markColor(2))
                }
                if busy {
                    ProgressView().frame(maxWidth: .infinity)
                } else {
                    PrimaryButton(title: "Войти через «Мою школу»") { showLogin = true }
                }
                Spacer().frame(height: 8)
            }
            .padding(24)
        }
        .sheet(isPresented: $showLogin) {
            LoginView(region: region, onDone: { r in
                showLogin = false
                finishLogin(r)
            }, onCancel: { showLogin = false })
        }
    }

    func finishLogin(_ r: LoginResult) {
        busy = true
        error = ""
        Task {
            do {
                let s = try await MshApi.bootstrap(region: region, token: r.token, refresh: r.refresh, profileHint: r.profileHint)
                model.setSession(s)
                busy = false
                await model.refresh()
            } catch {
                busy = false
                self.error = error.localizedDescription
            }
        }
    }
}
