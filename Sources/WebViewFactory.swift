// WebViewFactory.swift
// 来源：tt-P607/ChatGPT_Web (Apache-2.0)，按本项目需要调整注释与默认值
// 关键点：isOpaque = true。透明 WebView 会强制每帧做图层合成，是滚动掉帧的头号原因。

import WebKit

enum WebViewFactory {

    static func makeConfiguration() -> WKWebViewConfiguration {
        let c = WKWebViewConfiguration()
        c.websiteDataStore = .default()                       // cookie / localStorage / IndexedDB 全持久化
        c.defaultWebpagePreferences.allowsContentJavaScript = true
        c.allowsInlineMediaPlayback = true
        c.mediaTypesRequiringUserActionForPlayback = []       // 语音模式不需要每次点播放
        c.suppressesIncrementalRendering = false              // 增量渲染，长列表滚动更顺
        c.preferences.isFraudulentWebsiteWarningEnabled = true
        return c
    }

    static func makeWebView() -> WKWebView {
        let wv = WKWebView(frame: .zero, configuration: makeConfiguration())

        wv.allowsBackForwardNavigationGestures = true
        wv.allowsLinkPreview = true

        let sv = wv.scrollView
        sv.contentInsetAdjustmentBehavior = .automatic
        sv.keyboardDismissMode = .interactive
        sv.decelerationRate = .normal
        sv.bounces = true
        sv.alwaysBounceVertical = true

        // 不透明 + 与系统背景同色：避免 GPU 每帧混合
        wv.isOpaque = true
        wv.backgroundColor = .systemBackground
        sv.backgroundColor = .systemBackground

        // 不设 customUserAgent：保持与系统 Safari 同一条 WebKit 渲染管线，
        // 服务端会按真实 iOS 版本下发兼容代码。
        return wv
    }
}
