// WebViewController.swift
// 全屏 WKWebView + 顶部细进度条 + 下拉刷新 + 失败覆盖层
// 刻意不用 SwiftUI：@ObservedObject 会让 updateUIView 每帧被调用，滚动时明显掉帧。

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

    private var progressObs: NSKeyValueObservation?
    private var titleObs: NSKeyValueObservation?
    private var destinations: [ObjectIdentifier: URL] = [:]

    // MARK: - 生命周期

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground

        setupWebView()
        setupProgress()
        setupErrorBox()
        setupRefresh()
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
        retryButton.addTarget(self, action: #selector(retry), for: .touchUpInside)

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

    private func setupRefresh() {
        let rc = UIRefreshControl()
        rc.addTarget(self, action: #selector(onRefresh(_:)), for: .valueChanged)
        webView.scrollView.refreshControl = rc
    }

    private func observe() {
        progressObs = webView.observe(\.estimatedProgress, options: [.new]) { [weak self] wv, _ in
            // KVO 回调在主线程；直接改 UIProgressView，不经过任何响应式框架
            let v = Float(wv.estimatedProgress)
            guard let self else { return }
            self.progress.setProgress(v, animated: true)
            if v >= 1 {
                UIView.animate(withDuration: 0.25) { self.progress.alpha = 0 }
            } else if self.progress.alpha < 1 {
                UIView.animate(withDuration: 0.1) { self.progress.alpha = 1 }
            }
        }
        titleObs = webView.observe(\.title, options: [.new]) { [weak self] wv, _ in
            self?.title = wv.title
        }
    }

    // MARK: - 动作

    private func load() {
        var r = URLRequest(url: Self.home)
        // 有缓存先出缓存，下拉刷新再向服务器校验；冷启动体感最快
        r.cachePolicy = .returnCacheDataElseLoad
        r.timeoutInterval = 30
        webView.load(r)
    }

    @objc private func retry() {
        hideError()
        if webView.url == nil { load() } else { webView.reload() }
    }

    @objc private func onRefresh(_ rc: UIRefreshControl) {
        webView.reload()
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
            if rc.isRefreshing { rc.endRefreshing() }
        }
    }

    private func showError(_ text: String) {
        errorLabel.text = text
        errorBox.isHidden = false
        UIView.animate(withDuration: 0.2) { self.errorBox.alpha = 1 }
    }

    private func hideError() {
        UIView.animate(withDuration: 0.2) {
            self.errorBox.alpha = 0
        } completion: { _ in
            self.errorBox.isHidden = true
        }
    }

    private func fail(_ error: Error) {
        let e = error as NSError
        if e.code == NSURLErrorCancelled { return }          // 用户手势取消，不弹
        if (e.domain == "WebKitErrorDomain" && e.code == 102) { return }  // frame load interrupted（下载/跳转）
        showError(e.localizedDescription)
    }
}

// MARK: - WKNavigationDelegate

extension WebViewController: WKNavigationDelegate {

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        hideError()
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        webView.scrollView.refreshControl?.endRefreshing()
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        webView.scrollView.refreshControl?.endRefreshing()
        fail(error)
    }

    func webView(_ webView: WKWebView,
                 didFailProvisionalNavigation navigation: WKNavigation!,
                 withError error: Error) {
        webView.scrollView.refreshControl?.endRefreshing()
        fail(error)
    }

    /// Web Content Process 被系统回收（内存压力）后，自动重载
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
        // 非 HTML 主文档（附件、导出文件）交给系统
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
