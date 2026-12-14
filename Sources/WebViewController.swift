// WebViewController.swift
// 结构：2px 进度条 + 全屏 WKWebView。零原生控件。
//
// 仿原生客户端的逻辑：
//   - 顶部不留导航栏。WebView 从 safeAreaLayoutGuide.top 开始，网页拿到的
//     env(safe-area-inset-top) 为 0，ChatGPT 自己的 header 就贴着状态栏下方排，不重叠。
//   - 关掉 allowsBackForwardNavigationGestures。iOS 的侧滑边缘手势会抢网页自己的
//     侧栏拖拽，客户端的侧滑是开侧栏，不是浏览器后退。
//   - 刷新入口不做。客户端没有刷新按钮，页面失败时走错误覆盖层的「重试」。
//   - 底部到 view.bottomAnchor，让网页拿到 env(safe-area-inset-bottom)=34，
//     输入框自己让开 home indicator。
//
// 启动：黑色 splash（官方图标居中）盖住 WebView 首帧，didCommit 后淡出，
// 避免每次冷启动看到一片白。上次会话的 URL 存 UserDefaults，下次直接恢复。

import UIKit
import WebKit

final class WebViewController: UIViewController {

    private static let home = URL(string: "https://chatgpt.com/")!

    private let webView = WebViewFactory.makeWebView()
    private let progress = UIProgressView(progressViewStyle: .bar)
    private let policy = NavigationPolicy()

    private let splash = UIView()
    private let splashIcon = UIImageView()

    private let errorBox = UIView()
    private let errorLabel = UILabel()
    private let retryButton = UIButton(type: .system)

    private var progressObs: NSKeyValueObservation?
    private var destinations: [ObjectIdentifier: URL] = [:]
    private var splashGone = false

    private static let lastURLKey = "cg.lastURL"

    // MARK: - 生命周期

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        setupWebView()
        setupSplash()
        setupProgress()
        setupErrorBox()
        observe()
        load()
    }

    override var preferredStatusBarStyle: UIStatusBarStyle {
        traitCollection.userInterfaceStyle == .dark ? .lightContent : .darkContent
    }

    override func traitCollectionDidChange(_ previous: UITraitCollection?) {
        super.traitCollectionDidChange(previous)
        if previous?.userInterfaceStyle != traitCollection.userInterfaceStyle {
            setNeedsStatusBarAppearanceUpdate()
        }
    }

    // MARK: - 网页

    private func setupWebView() {
        webView.navigationDelegate = self
        webView.uiDelegate = WebUIDelegate.shared()
        webView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(webView)

        NSLayoutConstraint.activate([
            webView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            webView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            webView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            webView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
    }

    private func setupProgress() {
        progress.progressTintColor = .label
        progress.trackTintColor = .clear
        progress.translatesAutoresizingMaskIntoConstraints = false
        progress.alpha = 0
        view.addSubview(progress)

        NSLayoutConstraint.activate([
            progress.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            progress.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            progress.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            progress.heightAnchor.constraint(equalToConstant: 2),
        ])
    }

    private func setupErrorBox() {
        errorBox.translatesAutoresizingMaskIntoConstraints = false
        errorBox.backgroundColor = .systemBackground
        errorBox.isHidden = true
        errorBox.alpha = 0

        let stack = UIStackView()
        stack.axis = .vertical
        stack.spacing = 14
        stack.alignment = .center
        stack.translatesAutoresizingMaskIntoConstraints = false

        let icon = UIImageView(image: UIImage(systemName: "wifi.exclamationmark"))
        icon.tintColor = .secondaryLabel
        icon.contentMode = .scaleAspectFit
        icon.heightAnchor.constraint(equalToConstant: 44).isActive = true

        errorLabel.font = .preferredFont(forTextStyle: .footnote)
        errorLabel.textColor = .secondaryLabel
        errorLabel.numberOfLines = 0
        errorLabel.textAlignment = .center

        retryButton.setTitle("重试", for: .normal)
        retryButton.titleLabel?.font = .preferredFont(forTextStyle: .headline)
        retryButton.addTarget(self, action: #selector(reloadPage), for: .touchUpInside)

        stack.addArrangedSubview(icon)
        stack.addArrangedSubview(errorLabel)
        stack.addArrangedSubview(retryButton)

        errorBox.addSubview(stack)
        view.addSubview(errorBox)

        NSLayoutConstraint.activate([
            errorBox.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            errorBox.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            errorBox.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            errorBox.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            stack.centerXAnchor.constraint(equalTo: errorBox.centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: errorBox.centerYAnchor),
            stack.leadingAnchor.constraint(greaterThanOrEqualTo: errorBox.leadingAnchor, constant: 40),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: errorBox.trailingAnchor, constant: -40),
        ])
    }

    // MARK: - 启动占位

    private func setupSplash() {
        splash.backgroundColor = .black
        splash.translatesAutoresizingMaskIntoConstraints = false

        // 官方图标本身就是黑底白花环，铺在黑底上无缝
        if let path = Bundle.main.path(forResource: "AppIcon60x60@3x", ofType: "png"),
           let img = UIImage(contentsOfFile: path) {
            splashIcon.image = img
        } else {
            splashIcon.image = UIImage(named: "AppIcon60x60")
        }
        splashIcon.contentMode = .scaleAspectFit
        splashIcon.layer.cornerRadius = 18
        splashIcon.layer.cornerCurve = .continuous
        splashIcon.clipsToBounds = true
        splashIcon.translatesAutoresizingMaskIntoConstraints = false

        splash.addSubview(splashIcon)
        view.addSubview(splash)

        NSLayoutConstraint.activate([
            splash.topAnchor.constraint(equalTo: view.topAnchor),
            splash.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            splash.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            splash.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            splashIcon.centerXAnchor.constraint(equalTo: splash.centerXAnchor),
            splashIcon.centerYAnchor.constraint(equalTo: splash.centerYAnchor, constant: -20),
            splashIcon.widthAnchor.constraint(equalToConstant: 84),
            splashIcon.heightAnchor.constraint(equalToConstant: 84),
        ])
    }

    private func hideSplash() {
        guard !splashGone else { return }
        splashGone = true
        UIView.animate(withDuration: 0.28, delay: 0.05, options: [.curveEaseOut]) {
            self.splash.alpha = 0
        } completion: { _ in
            self.splash.isHidden = true
        }
    }

    // MARK: - 会话恢复

    /// 只恢复会话页与首页；登录跳转、设置页一律回首页，避免重启卡在中间态
    private func restoreURL() -> URL {
        guard let s = UserDefaults.standard.string(forKey: Self.lastURLKey),
              let u = URL(string: s),
              u.scheme == "https",
              let h = u.host?.lowercased(),
              h == "chatgpt.com" || h.hasSuffix(".chatgpt.com") else {
            return Self.home
        }
        let p = u.path
        if p == "/" || p.hasPrefix("/c/") || p.hasPrefix("/g/") { return u }
        return Self.home
    }

    private func saveURL(_ url: URL?) {
        guard let url, let h = url.host?.lowercased(),
              h == "chatgpt.com" || h.hasSuffix(".chatgpt.com") else { return }
        let p = url.path
        guard p == "/" || p.hasPrefix("/c/") || p.hasPrefix("/g/") else { return }
        UserDefaults.standard.set(url.absoluteString, forKey: Self.lastURLKey)
    }

    // MARK: - 观察

    private func observe() {
        progressObs = webView.observe(\.estimatedProgress, options: [.new]) { [weak self] wv, _ in
            let v = Float(wv.estimatedProgress)
            guard let self else { return }
            self.progress.setProgress(v, animated: true)
            if v >= 1 {
                UIView.animate(withDuration: 0.25) { self.progress.alpha = 0 }
            } else if self.progress.alpha < 1 {
                UIView.animate(withDuration: 0.1) { self.progress.alpha = 1 }
            }
        }
    }

    // MARK: - 动作

    private func load() {
        var r = URLRequest(url: restoreURL())
        r.cachePolicy = .returnCacheDataElseLoad
        r.timeoutInterval = 30
        webView.load(r)
    }

    @objc private func reloadPage() {
        hideError()
        if webView.url == nil { load() } else { webView.reload() }
    }

    private func showError(_ text: String) {
        errorLabel.text = text
        errorBox.isHidden = false
        UIView.animate(withDuration: 0.2) { self.errorBox.alpha = 1 }
    }

    private func hideError() {
        guard !errorBox.isHidden else { return }
        UIView.animate(withDuration: 0.2) {
            self.errorBox.alpha = 0
        } completion: { _ in
            self.errorBox.isHidden = true
        }
    }

    private func fail(_ error: Error) {
        hideSplash()
        let e = error as NSError
        if e.code == NSURLErrorCancelled { return }
        if e.domain == "WebKitErrorDomain" && e.code == 102 { return }
        showError(e.localizedDescription)
    }
}

// MARK: - WKNavigationDelegate

extension WebViewController: WKNavigationDelegate {

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        hideError()
    }

    /// 内容开始上屏，这时撤掉 splash 不会露出空白
    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        hideSplash()
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        hideSplash()
        saveURL(webView.url)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        fail(error)
    }

    func webView(_ webView: WKWebView,
                 didFailProvisionalNavigation navigation: WKNavigation!,
                 withError error: Error) {
        fail(error)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        webView.reload()
    }

    func webView(_ webView: WKWebView,
                 decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {

        guard let url = action.request.url else { decisionHandler(.allow); return }

        switch policy.decision(for: url,
                               sourceURL: webView.url,
                               isMainFrame: action.targetFrame?.isMainFrame ?? true,
                               navigationType: action.navigationType) {
        case .allow:
            decisionHandler(.allow)
        case .openExternally:
            UIApplication.shared.open(url)
            decisionHandler(.cancel)
        case .block:
            decisionHandler(.cancel)
        }
    }

    func webView(_ webView: WKWebView,
                 decidePolicyFor response: WKNavigationResponse,
                 decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
        if response.isForMainFrame, !response.canShowMIMEType {
            decisionHandler(.download)
            return
        }
        decisionHandler(.allow)
    }
}

// MARK: - 下载

extension WebViewController: WKDownloadDelegate {

    func webView(_ webView: WKWebView,
                 navigationAction: WKNavigationAction,
                 didBecome download: WKDownload) {
        download.delegate = self
    }

    func webView(_ webView: WKWebView,
                 navigationResponse: WKNavigationResponse,
                 didBecome download: WKDownload) {
        download.delegate = self
    }

    func download(_ download: WKDownload,
                  decideDestinationUsing response: URLResponse,
                  suggestedFilename: String,
                  completionHandler: @escaping (URL?) -> Void) {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(suggestedFilename)
        try? FileManager.default.removeItem(at: url)
        destinations[ObjectIdentifier(download)] = url
        completionHandler(url)
    }

    func downloadDidFinish(_ download: WKDownload) {
        guard let url = destinations.removeValue(forKey: ObjectIdentifier(download)) else { return }
        let ac = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        if let pop = ac.popoverPresentationController {
            pop.sourceView = view
            pop.sourceRect = CGRect(x: view.bounds.midX, y: view.bounds.midY, width: 0, height: 0)
        }
        present(ac, animated: true)
    }

    func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) {
        destinations.removeValue(forKey: ObjectIdentifier(download))
    }
}
