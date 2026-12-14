// WebViewController.swift
// 全屏 WKWebView + 顶部细进度条 + 右侧悬浮工具条 + 失败覆盖层
//
// 刻意不用 SwiftUI，也不做下拉刷新：
//   - SwiftUI 的 @ObservedObject 会让 updateUIView 每帧被调用
//   - UIRefreshControl 与 ChatGPT 的 column-reverse 时间线冲突（quangtruong2003 v1.10.11 结论）
// 刷新改由悬浮工具条承担，位置贴右侧边缘，避开底部输入框。

import UIKit
import WebKit

final class WebViewController: UIViewController {

    private static let home = URL(string: "https://chatgpt.com/")!

    private let webView = WebViewFactory.makeWebView()
    private let progress = UIProgressView(progressViewStyle: .bar)
    private let policy = NavigationPolicy()

    private let errorBox = UIView()
    private let errorLabel = UILabel()
    private let retryButton = UIButton(type: .system)

    private let dock = UIVisualEffectView(effect: UIBlurEffect(style: .systemThinMaterial))
    private let backButton = UIButton(type: .system)
    private let reloadButton = UIButton(type: .system)
    private let newChatButton = UIButton(type: .system)

    private var progressObs: NSKeyValueObservation?
    private var canBackObs: NSKeyValueObservation?
    private var destinations: [ObjectIdentifier: URL] = [:]

    // MARK: - 生命周期

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        setupWebView()
        setupProgress()
        setupDock()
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

    // MARK: - 搭建

    private func setupWebView() {
        webView.navigationDelegate = self
        webView.uiDelegate = WebUIDelegate.shared()
        webView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(webView)

        NSLayoutConstraint.activate([
            webView.topAnchor.constraint(equalTo: view.topAnchor),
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

    private func setupDock() {
        dock.translatesAutoresizingMaskIntoConstraints = false
        dock.layer.cornerRadius = 22
        dock.layer.cornerCurve = .continuous
        dock.clipsToBounds = true

        let stack = UIStackView(arrangedSubviews: [backButton, reloadButton, newChatButton])
        stack.axis = .vertical
        stack.spacing = 4
        stack.alignment = .center
        stack.translatesAutoresizingMaskIntoConstraints = false

        configure(backButton, system: "chevron.backward", action: #selector(goBack))
        configure(reloadButton, system: "arrow.clockwise", action: #selector(reloadPage))
        configure(newChatButton, system: "square.and.pencil", action: #selector(newChat))

        dock.contentView.addSubview(stack)
        view.addSubview(dock)

        NSLayoutConstraint.activate([
            dock.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -6),
            dock.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            dock.widthAnchor.constraint(equalToConstant: 44),

            stack.topAnchor.constraint(equalTo: dock.contentView.topAnchor, constant: 6),
            stack.bottomAnchor.constraint(equalTo: dock.contentView.bottomAnchor, constant: -6),
            stack.leadingAnchor.constraint(equalTo: dock.contentView.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: dock.contentView.trailingAnchor),
        ])
    }

    private func configure(_ button: UIButton, system: String, action: Selector) {
        let cfg = UIImage.SymbolConfiguration(pointSize: 15, weight: .semibold)
        button.setImage(UIImage(systemName: system, withConfiguration: cfg), for: .normal)
        button.tintColor = .label
        button.addTarget(self, action: action, for: .touchUpInside)
        button.widthAnchor.constraint(equalToConstant: 44).isActive = true
        button.heightAnchor.constraint(equalToConstant: 34).isActive = true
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
            errorBox.topAnchor.constraint(equalTo: view.topAnchor),
            errorBox.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            errorBox.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            errorBox.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            stack.centerXAnchor.constraint(equalTo: errorBox.centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: errorBox.centerYAnchor),
            stack.leadingAnchor.constraint(greaterThanOrEqualTo: errorBox.leadingAnchor, constant: 40),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: errorBox.trailingAnchor, constant: -40),
        ])
    }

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
        canBackObs = webView.observe(\.canGoBack, options: [.new]) { [weak self] wv, _ in
            self?.backButton.isEnabled = wv.canGoBack
            self?.backButton.alpha = wv.canGoBack ? 1 : 0.3
        }
    }

    // MARK: - 动作

    private func load() {
        var r = URLRequest(url: Self.home)
        r.cachePolicy = .returnCacheDataElseLoad
        r.timeoutInterval = 30
        webView.load(r)
    }

    @objc private func goBack() {
        if webView.canGoBack { webView.goBack() }
    }

    @objc private func reloadPage() {
        hideError()
        if webView.url == nil { load() } else { webView.reload() }
    }

    @objc private func newChat() {
        hideError()
        webView.load(URLRequest(url: Self.home))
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

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        fail(error)
    }

    func webView(_ webView: WKWebView,
                 didFailProvisionalNavigation navigation: WKNavigation!,
                 withError error: Error) {
        fail(error)
    }

    /// Web Content Process 被系统回收后自动重载，避免白屏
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
