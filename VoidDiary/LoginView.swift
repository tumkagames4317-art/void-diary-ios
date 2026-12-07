import SwiftUI
import WebKit

struct LoginResult {
    var token: String
    var refresh: String?
    var profileHint: Int64
}

struct LoginView: View {
    let region: Region
    var onDone: (LoginResult) -> Void
    var onCancel: () -> Void
    @State private var message = "Войди через Госуслуги — окно закроется само"

    var body: some View {
        NavigationStack {
            ZStack(alignment: .bottom) {
                WebLogin(region: region, onDone: onDone, onMessage: { message = $0 })
                    .ignoresSafeArea(edges: .bottom)
                Text(message)
                    .font(.system(size: 13, weight: .medium, design: .rounded))
                    .foregroundColor(Theme.text)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(Capsule().fill(Theme.card))
                    .overlay(Capsule().stroke(Theme.line, lineWidth: 1))
                    .padding(.bottom, 12)
            }
            .navigationTitle("Моя школа")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Закрыть", action: onCancel)
                }
            }
        }
    }
}

struct WebLogin: UIViewRepresentable {
    let region: Region
    var onDone: (LoginResult) -> Void
    var onMessage: (String) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> WKWebView {
        let cfg = WKWebViewConfiguration()
        cfg.websiteDataStore = WKWebsiteDataStore.default()
        let w = WKWebView(frame: .zero, configuration: cfg)
        w.customUserAgent = MshApi.userAgent
        w.navigationDelegate = context.coordinator
        context.coordinator.web = w
        context.coordinator.startPolling()
        if let u = URL(string: region.loginURL) { w.load(URLRequest(url: u)) }
        return w
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}

    static func dismantleUIView(_ uiView: WKWebView, coordinator: Coordinator) {
        coordinator.stop()
    }

    final class Coordinator: NSObject, WKNavigationDelegate {
        var parent: WebLogin
        weak var web: WKWebView?
        var timer: Timer?
        var finished = false

        init(_ p: WebLogin) { parent = p }

        func stop() {
            timer?.invalidate()
            timer = nil
        }

        func startPolling() {
            timer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
                self?.checkCookies()
            }
        }

        func finish(_ r: LoginResult) {
            if finished { return }
            finished = true
            stop()
            DispatchQueue.main.async { self.parent.onDone(r) }
        }

        func checkCookies() {
            if finished { return }
            let hosts = parent.region.cookieHosts
            WKWebsiteDataStore.default().httpCookieStore.getAllCookies { [weak self] cookies in
                guard let self = self, !self.finished else { return }
                var token: String? = nil
                var profile: Int64 = 0
                for c in cookies {
                    let dom = c.domain.hasPrefix(".") ? String(c.domain.dropFirst()) : c.domain
                    let match = hosts.contains { h in h == dom || h.hasSuffix("." + dom) || dom.hasSuffix("." + h) }
                    if !match { continue }
                    if ["aupd_token", "auth_token", "mes_session"].contains(c.name) && looksValidToken(c.value) {
                        token = c.value
                    }
                    if c.name == "profile_id", let n = Int64(c.value) { profile = n }
                }
                if let t = token {
                    self.finish(LoginResult(token: t, refresh: nil, profileHint: profile))
                }
            }
        }

        func allows(url: URL) -> Bool {
            // true = продолжать загрузку
            let scheme = (url.scheme ?? "").lowercased()
            if scheme == "dnevnik-myschool" {
                handleRedirect(url)
                return false
            }
            if let comps = URLComponents(url: url, resolvingAgainstBaseURL: false),
               let t = comps.queryItems?.first(where: { $0.name == "token" })?.value,
               looksValidToken(t) {
                finish(LoginResult(token: t, refresh: nil, profileHint: 0))
            }
            return true
        }

        func handleRedirect(_ url: URL) {
            guard let comps = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return }
            let items = comps.queryItems ?? []
            if let t = items.first(where: { $0.name == "token" })?.value, looksValidToken(t) {
                finish(LoginResult(token: t, refresh: nil, profileHint: 0))
                return
            }
            guard let code = items.first(where: { $0.name == "code" })?.value else { return }
            let state = items.first(where: { $0.name == "state" })?.value
            parent.onMessage("Получаю доступ к дневнику…")
            let region = parent.region
            Task {
                do {
                    let pair = try await MshApi.exchangeCode(region: region, code: code, state: state)
                    self.finish(LoginResult(token: pair.token, refresh: pair.refresh, profileHint: 0))
                } catch {
                    await MainActor.run {
                        self.parent.onMessage("Не вышло: " + error.localizedDescription)
                    }
                }
            }
        }

        func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                     decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            if let u = navigationAction.request.url, !allows(url: u) {
                decisionHandler(.cancel)
            } else {
                decisionHandler(.allow)
            }
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            checkCookies()
        }
    }
}
