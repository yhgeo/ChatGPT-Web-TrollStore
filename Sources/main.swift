// ChatGPT Web · TrollStore 壳
// SwiftUI + WKWebView，iOS 16.0+，无第三方依赖
//
// 编译：
//   xcrun --sdk iphoneos swiftc -target arm64-apple-ios16.0 \
//     -sdk $(xcrun --sdk iphoneos --show-sdk-path) \
//     -swift-version 5 -parse-as-library -O -whole-module-optimization \
//     -o ChatGPTWeb Sources/main.swift

import SwiftUI
import WebKit
import UniformTypeIdentifiers

let kHome = URL(string: "https://chatgpt.com/")!

// MARK: - 模型

final class WebModel: NSObject, ObservableObject {

    @Published var progress: Double = 0
    @Published var title: String = "ChatGPT"
    @Published var canGoBack = false
    @Published var canGoForward = false
    @Published var offline: String? = nil
    @Published var ready = false

    weak var webView: WKWebView?
    private var obs: [NSKeyValueObservation] = []

    func attach(_ wv: WKWebView) {
        webView = wv
        obs = [
            wv.observe(\.estimatedProgress, options: [.new]) { [weak self] o, _ in
                let v = o.estimatedProgress
                DispatchQueue.main.async { self?.progress = v }
            },
            wv.observe(\.canGoBack, options: [.new]) { [weak self] o, _ in
                let v = o.canGoBack
                DispatchQueue.main.async { self?.canGoBack = v }
            },
            wv.observe(\.canGoForward, options: [.new]) { [weak self] o, _ in
                let v = o.canGoForward
                DispatchQueue.main.async { self?.canGoForward = v }
            },
            wv.observe(\.title, options: [.new]) { [weak self] o, _ in
                let v = o.title ?? "ChatGPT"
                DispatchQueue.main.async { self?.title = v }
            },
        ]
    }

    func load() {
        guard let wv = webView else { return }
        wv.load(URLRequest(url: kHome, cachePolicy: .useProtocolCachePolicy, timeoutInterval: 30))
    }

    func reload() {
        offline = nil
        if let wv = webView, wv.url == nil { load() } else { webView?.reload() }
    }

    func goBack() { webView?.goBack() }
    func goForward() { webView?.goForward() }
}

// MARK: - 导航 / UI 代理

extension WebModel: WKNavigationDelegate {

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        DispatchQueue.main.async { self.offline = nil }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        DispatchQueue.main.async {
            self.progress = 0
            self.ready = true
            self.offline = nil
        }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        handle(error)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        handle(error)
    }

    private func handle(_ error: Error) {
        let ns = error as NSError
        // -999 是主动取消，别当错误弹
        if ns.code == NSURLErrorCancelled { return }
        DispatchQueue.main.async { self.offline = ns.localizedDescription }
    }

    func webView(_ webView: WKWebView,
                 decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let url = action.request.url else { decisionHandler(.allow); return }
        let host = (url.host ?? "").lowercased()
        let internalHosts = ["chatgpt.com", "openai.com", "oaistatic.com",
                             "oaiusercontent.com", "auth0.com", "stripe.com"]
        if action.navigationType == .linkActivated,
           !internalHosts.contains(where: { host.hasSuffix($0) }) {
            UIApplication.shared.open(url)
            decisionHandler(.cancel)
            return
        }
        decisionHandler(.allow)
    }
}

// MARK: - WKWebView 包装

struct WebViewBox: UIViewRepresentable {

    @ObservedObject var model: WebModel
    @Binding var reloadToken: Int

    func makeUIView(context: Context) -> WKWebView {
        let cfg = WKWebViewConfiguration()
        cfg.websiteDataStore = .default()          // cookie / 登录态持久化
        cfg.allowsInlineMediaPlayback = true
        cfg.mediaTypesRequiringUserActionForPlayback = []
        cfg.defaultWebpagePreferences.allowsContentJavaScript = true
        cfg.preferences.isFraudulentWebsiteWarningEnabled = false

        let wv = WKWebView(frame: .zero, configuration: cfg)
        wv.navigationDelegate = model
        wv.uiDelegate = WebUIDelegate.shared()
        wv.allowsBackForwardNavigationGestures = true
        wv.allowsLinkPreview = true
        wv.scrollView.keyboardDismissMode = .interactive
        wv.scrollView.contentInsetAdjustmentBehavior = .automatic
        wv.isOpaque = false
        wv.backgroundColor = .systemBackground

        model.attach(wv)
        model.load()
        return wv
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {
        if context.coordinator.lastReload != reloadToken {
            context.coordinator.lastReload = reloadToken
            model.load()
        }
    }

    func makeCoordinator() -> Coord { Coord() }

    final class Coord {
        var lastReload = 0
    }
}

// MARK: - 界面

struct ContentView: View {

    @StateObject private var model = WebModel()
    @State private var reloadToken = 0
    @State private var showMenu = false

    var body: some View {
        ZStack(alignment: .top) {
            WebViewBox(model: model, reloadToken: $reloadToken)
                .ignoresSafeArea(.container, edges: .bottom)
                .ignoresSafeArea(.keyboard, edges: .bottom)

            if model.progress > 0 && model.progress < 1 {
                ProgressView(value: model.progress)
                    .progressViewStyle(.linear)
                    .frame(height: 2)
            }

            if let err = model.offline {
                VStack(spacing: 12) {
                    Image(systemName: "wifi.exclamationmark")
                        .font(.largeTitle)
                    Text("加载失败").font(.headline)
                    Text(err).font(.caption).multilineTextAlignment(.center)
                    Button("重试") { model.reload() }
                        .buttonStyle(.borderedProminent)
                }
                .padding(24)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
                .padding(40)
                .frame(maxHeight: .infinity)
            }
        }
        .toolbar {
            ToolbarItemGroup(placement: .bottomBar) {
                Button { model.goBack() } label: {
                    Image(systemName: "chevron.backward")
                }
                .disabled(!model.canGoBack)

                Button { model.goForward() } label: {
                    Image(systemName: "chevron.forward")
                }
                .disabled(!model.canGoForward)

                Spacer()

                Button { reloadToken += 1 } label: {
                    Image(systemName: "arrow.clockwise")
                }

                Spacer()

                Button { showMenu = true } label: {
                    Image(systemName: "ellipsis.circle")
                }
            }
        }
        .confirmationDialog("选项", isPresented: $showMenu) {
            Button("回到首页") { reloadToken += 1 }
            Button("清除缓存并重载") {
                let types = WKWebsiteDataStore.allWebsiteDataTypes()
                WKWebsiteDataStore.default().removeData(ofTypes: types, modifiedSince: .distantPast) {
                    DispatchQueue.main.async { reloadToken += 1 }
                }
            }
            Button("取消", role: .cancel) {}
        }
    }
}

@main
struct ChatGPTWebApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
                .preferredColorScheme(nil)
        }
    }
}
