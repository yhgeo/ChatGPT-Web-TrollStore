// WebViewController.swift
// 2px 进度条 + 全屏 WKWebView，零常驻原生控件。
//
// 动画：
//   - 启动：黑底 splash → didCommit 时与 WebView 交叉淡化（spring），图标轻微回弹
//   - 错误层：从下方 10pt 浮现 + spring 曲线，不是硬切
//   - 加载完成：一次 soft 触感
//
// 稳定性：
//   - didSameDocumentNavigation 里存 URL。ChatGPT 是 SPA，切会话走 pushState，
//     只触发这个回调，不触发 didFinish —— 不接它，会话恢复只会记住第一次打开的那条。
//   - saveURL 去重，避免每次导航都写 UserDefaults。
//   - Web 进程被回收时先记 URL 再 reload。
//
// 性能：
//   - 进度条 50ms 节流，且不用 setProgress(animated:)（每帧新建 CA 动画反而更卡）。

import UIKit
import WebKit

final class WebViewController: UIViewController {

    private static let home = URL(string: "https://chatgpt.com/")!
    private static let lastURLKey = "cg.lastURL"

    private let webView = WebViewFactory.makeWebView()
    private let progress = UIProgressView(progressViewStyle: .bar)
    private let policy = NavigationPolicy()

    private let splash = UIView()
    private let splashIcon = UIImageView()

    private let errorBox = UIView()
    private let errorStack = UIStackView()
    private let errorLabel = UILabel()
    private let retryButton = UIButton(type: .system)

    private var progressObs: NSKeyValueObservation?
    private var destinations: [ObjectIdentifier: URL] = [:]

    private var splashGone = false
    private var lastSavedURL: String?
    private var lastProgressAt: CFTimeInterval = 0
    private let haptic = UIImpactFeedbackGenerator(style: .soft)

    // MARK: - 生命周期

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        setupWebView()
        setupSplash()
        setupProgress()
        setupErrorBox()
        observe()
        haptic.prepare()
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
        webView.alpha = 0                     // 等 didCommit 再浮现，和 splash 交叉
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

        errorStack.axis = .vertical
        errorStack.spacing = 14
        errorStack.alignment = .center
        errorStack.translatesAutoresizingMaskIntoConstraints = false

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

        errorStack.addArrangedSubview(icon)
        errorStack.addArrangedSubview(errorLabel)
        errorStack.addArrangedSubview(retryButton)

        errorBox.addSubview(errorStack)
        view.addSubview(errorBox)

        NSLayoutConstraint.activate([
            errorBox.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            errorBox.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            errorBox.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            errorBox.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            errorStack.centerXAnchor.constraint(equalTo: errorBox.centerXAnchor),
            errorStack.centerYAnchor.constraint(equalTo: errorBox.centerYAnchor),
            errorStack.leadingAnchor.constraint(greaterThanOrEqualTo: errorBox.leadingAnchor, constant: 40),
            errorStack.trailingAnchor.constraint(lessThanOrEqualTo: errorBox.trailingAnchor, constant: -40),
        ])
    }

    // MARK: - 启动占位

    private func setupSplash() {
        splash.backgroundColor = .black
        splash.translatesAutoresizingMaskIntoConstraints = false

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

    /// 交叉淡化：网页浮现的同时 splash 退场，图标轻微回弹
    private func hideSplash() {
        guard !splashGone else { return }
        splashGone = true

        UIView.animate(withDuration: 0.32, delay: 0, options: [.curveEaseOut]) {
            self.webView.alpha = 1
        }

        UIView.animate(withDuration: 0.42,
                       delay: 0.04,
                       usingSpringWithDamping: 0.88,
                       initialSpringVelocity: 0.2,
                       options: [.allowUserInteraction]) {
            self.splash.alpha = 0
            self.splashIcon.transform = CGAffineTransform(scaleX: 1.06, y: 1.06)
        } completion: { _ in
            self.splash.isHidden = true
            self.splashIcon.transform = .identity
            self.haptic.impactOccurred()
        }
    }

    // MARK: - 会话恢复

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

    /// 只记会话页与首页；登录跳转、设置页一律忽略，避免重启卡在中间态
    private func saveURL(_ url: URL?) {
        guard let url, let h = url.host?.lowercased(),
              h == "chatgpt.com" || h.hasSuffix(".chatgpt.com") else { return }
        let p = url.path
        guard p == "/" || p.hasPrefix("/c/") || p.hasPrefix("/g/") else { return }

        let s = url.absoluteString
        guard s != lastSavedURL else { return }       // 去重，别每次导航都写盘
        lastSavedURL = s
        UserDefaults.standard.set(s, forKey: Self.lastURLKey)
    }

    // MARK: - 观察

    private func observe() {
        progressObs = webView.observe(\.estimatedProgress, options: [.new]) { [weak self] wv, _ in
            guard let self else { return }
            let v = Float(wv.estimatedProgress)

            // 50ms 节流：WebKit 的 estimatedProgress 会高频触发，逐帧驱动 CA 动画反而掉帧
            let now = CACurrentMediaTime()
            if v < 1, now - self.lastProgressAt < 0.05 { return }
            self.lastProgressAt = now

            self.progress.setProgress(v, animated: false)
            if v >= 1 {
                UIView.animate(withDuration: 0.28) { self.progress.alpha = 0 }
            } else if self.progress.alpha < 1 {
                UIView.animate(withDuration: 0.12) { self.progress.alpha = 1 }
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
        guard errorBox.isHidden else { errorLabel.text = text; return }
        errorLabel.text = text
        errorBox.isHidden = false
        errorBox.alpha = 0
        errorStack.transform = CGAffineTransform(translationX: 0, y: 10)

        UIView.animate(withDuration: 0.46,
                       delay: 0,
                       usingSpringWithDamping: 0.86,
                       initialSpringVelocity: 0.3,
                       options: [.allowUserInteraction]) {
            self.errorBox.alpha = 1
            self.errorStack.transform = .identity
        }
    }

    private func hideError() {
        guard !errorBox.isHidden else { return }
        UIView.animate(withDuration: 0.2, delay: 0, options: [.curveEaseIn]) {
            self.errorBox.alpha = 0
        } completion: { _ in
            self.errorBox.isHidden = true
            self.errorStack.transform = .identity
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

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        hideSplash()
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        hideSplash()
        saveURL(webView.url)
    }

    /// SPA 路由变化走这里，不走 didFinish。ChatGPT 切会话全靠它。
    func webView(_ webView: WKWebView, didSameDocumentNavigation navigation: WKNavigation!) {
        saveURL(webView.url)
    }

    func webView(_ webView: WKWebView,
                 didReceiveServerRedirectForProvisionalNavigation navigation: WKNavigation!) {
        // 登录跳转（OAuth）会走这里，不当作失败
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        fail(error)
    }

    func webView(_ webView: WKWebView,
                 didFailProvisionalNavigation navigation: WKNavigation!,
                 withError error: Error) {
        fail(error)
    }

    /// Web Content Process 被系统回收：先记下当前位置再重载
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        saveURL(webView.url)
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
