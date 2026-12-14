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
import PhotosUI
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
    private var pickerHandler: (([URL]?) -> Void)?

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

extension WebModel: WKUIDelegate {

    func webView(_ webView: WKWebView,
                 runJavaScriptAlertPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo,
                 completionHandler: @escaping () -> Void) {
        let a = UIAlertController(title: nil, message: message, preferredStyle: .alert)
        a.addAction(UIAlertAction(title: "好", style: .default) { _ in completionHandler() })
        Self.topVC()?.present(a, animated: true)
    }

    func webView(_ webView: WKWebView,
                 runJavaScriptConfirmPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo,
                 completionHandler: @escaping (Bool) -> Void) {
        let a = UIAlertController(title: nil, message: message, preferredStyle: .alert)
        a.addAction(UIAlertAction(title: "取消", style: .cancel) { _ in completionHandler(false) })
        a.addAction(UIAlertAction(title: "确定", style: .default) { _ in completionHandler(true) })
        Self.topVC()?.present(a, animated: true)
    }

    func webView(_ webView: WKWebView,
                 runJavaScriptTextInputPanelWithPrompt prompt: String,
                 defaultText: String?,
                 initiatedByFrame frame: WKFrameInfo,
                 completionHandler: @escaping (String?) -> Void) {
        let a = UIAlertController(title: nil, message: prompt, preferredStyle: .alert)
        a.addTextField { $0.text = defaultText }
        a.addAction(UIAlertAction(title: "取消", style: .cancel) { _ in completionHandler(nil) })
        a.addAction(UIAlertAction(title: "确定", style: .default) { _ in
            completionHandler(a.textFields?.first?.text)
        })
        Self.topVC()?.present(a, animated: true)
    }

    /// 网页里的 <input type=file>：先问「照片」还是「文件」
    func webView(_ webView: WKWebView,
                 runOpenPanelWith parameters: WKOpenPanelParameters,
                 initiatedByFrame frame: WKFrameInfo,
                 completionHandler: @escaping ([URL]?) -> Void) {
        pickerHandler = completionHandler
        let sheet = UIAlertController(title: "选择来源", message: nil, preferredStyle: .actionSheet)
        sheet.addAction(UIAlertAction(title: "照片图库", style: .default) { [weak self] _ in
            self?.presentPhotos()
        })
        sheet.addAction(UIAlertAction(title: "文件", style: .default) { [weak self] _ in
            self?.presentFiles()
        })
        sheet.addAction(UIAlertAction(title: "取消", style: .cancel) { [weak self] _ in
            self?.finishPick(nil)
        })
        if let pop = sheet.popoverPresentationController, let v = Self.topVC()?.view {
            pop.sourceView = v
            pop.sourceRect = CGRect(x: v.bounds.midX, y: v.bounds.maxY, width: 0, height: 0)
        }
        Self.topVC()?.present(sheet, animated: true)
    }

    private func presentPhotos() {
        var cfg = PHPickerConfiguration(photoLibrary: .shared())
        cfg.selectionLimit = 1
        cfg.filter = .any(of: [.images, .videos])
        let p = PHPickerViewController(configuration: cfg)
        p.delegate = self
        Self.topVC()?.present(p, animated: true)
    }

    private func presentFiles() {
        let p = UIDocumentPickerViewController(forOpeningContentTypes: [.item], asCopy: true)
        p.delegate = self
        p.allowsMultipleSelection = false
        Self.topVC()?.present(p, animated: true)
    }

    fileprivate func finishPick(_ urls: [URL]?) {
        pickerHandler?(urls)
        pickerHandler = nil
    }

    static func topVC() -> UIViewController? {
        let scene = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first { $0.activationState == .foregroundActive } ?? UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }.first
        var vc = scene?.windows.first(where: { $0.isKeyWindow })?.rootViewController
        while let p = vc?.presentedViewController { vc = p }
        return vc
    }
}

extension WebModel: PHPickerViewControllerDelegate {
    func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
        picker.dismiss(animated: true)
        guard let item = results.first?.itemProvider else { finishPick(nil); return }
        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathExtension(item.hasItemConformingToTypeIdentifier(UTType.movie.identifier) ? "mov" : "jpg")
        let typeID = item.hasItemConformingToTypeIdentifier(UTType.movie.identifier)
            ? UTType.movie.identifier : UTType.image.identifier
        item.loadFileRepresentation(forTypeIdentifier: typeID) { url, _ in
            guard let url = url else {
                DispatchQueue.main.async { self.finishPick(nil) }
                return
            }
            try? FileManager.default.copyItem(at: url, to: tmp)
            DispatchQueue.main.async { self.finishPick([tmp]) }
        }
    }
}

extension WebModel: UIDocumentPickerDelegate {
    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        finishPick(urls)
    }
    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
        finishPick(nil)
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
        wv.uiDelegate = model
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
