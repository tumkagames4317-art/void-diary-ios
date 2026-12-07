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

enum WelcomeSheet: String, Identifiable {
    case msh, netRegion, netLogin
    var id: String { rawValue }
}

struct WelcomeView: View {
    @EnvironmentObject var model: AppModel
    @AppStorage("mshRegion") private var mshRegion = Region.mosreg.rawValue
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
                    sourceCard("Моя школа", "Подмосковье и Москва, вход через Госуслуги или mos.ru") { sheet = .msh }
                    sourceCard("Сетевой город", "Образование: свой регион и вход на настоящем сайте") { sheet = .netRegion }
                }
                if !error.isEmpty {
                    Text(error).font(.system(size: 13)).foregroundColor(Theme.markColor(2))
                }
                if busy { ProgressView().frame(maxWidth: .infinity) }
                Spacer().frame(height: 8)
            }
            .padding(24)
        }
        .sheet(item: $sheet) { s in
            switch s {
            case .msh:
                MshLoginSheet(initial: Region(rawValue: mshRegion) ?? .mosreg,
                              onDone: { region, r in
                                  mshRegion = region.rawValue
                                  sheet = nil
                                  finishMsh(region, r)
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

    func finishMsh(_ region: Region, _ r: LoginResult) {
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

    func finishNet(_ r: NetLogin) {
        busy = true
        error = ""
        var s = Session(region: .mosreg, token: "", refresh: nil, profileId: 0, studentId: 0,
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

struct MshLoginSheet: View {
    @State var region: Region
    var onDone: (Region, LoginResult) -> Void
    var onCancel: () -> Void

    init(initial: Region, onDone: @escaping (Region, LoginResult) -> Void, onCancel: @escaping () -> Void) {
        _region = State(initialValue: initial)
        self.onDone = onDone
        self.onCancel = onCancel
    }

    var body: some View {
        VStack(spacing: 0) {
            Picker("", selection: $region) {
                Text("Подмосковье").tag(Region.mosreg)
                Text("Москва").tag(Region.moscow)
            }
            .pickerStyle(.segmented)
            .padding(12)
            LoginView(region: region, onDone: { r in onDone(region, r) }, onCancel: onCancel)
                .id(region)
        }
        .background(VoidBackground())
    }
}
