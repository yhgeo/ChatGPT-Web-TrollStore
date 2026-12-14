// WebViewFactory.swift
// 配置依据三处实测结论合并：
//   tt-P607/ChatGPT_Web                        —— isOpaque / 增量渲染
//   quangtruong2003/chatgpt-ios-wrapper v1.10.11 —— 移除 refreshControl 与强制 bounce
//   Akuma1tko/ChatGPT-WebView                  —— viewport 注入（已移到 WebScripts）
//
// contentInsetAdjustmentBehavior 必须是 .never：ChatGPT 自己按 env(safe-area-inset-*) 排版，
// WebKit 再叠一次 automatic inset 会多出一条空白并让滚动时布局抖动。

import WebKit

enum WebViewFactory {

    static func makeConfiguration() -> WKWebViewConfiguration {
        let c = WKWebViewConfiguration()
        c.websiteDataStore = .default()
        c.defaultWebpagePreferences.allowsContentJavaScript = true
        c.allowsInlineMediaPlayback = true
        c.mediaTypesRequiringUserActionForPlayback = []
        c.suppressesIncrementalRendering = false
        c.preferences.isFraudulentWebsiteWarningEnabled = true

        let ucc = WKUserContentController()
        ucc.addUserScript(WebScripts.viewport)
        ucc.addUserScript(WebScripts.touchCallout)
        ucc.addUserScript(WebScripts.modelBadge)
        c.userContentController = ucc

        return c
    }

    static func makeWebView() -> WKWebView {
        let wv = WKWebView(frame: .zero, configuration: makeConfiguration())

        wv.allowsBackForwardNavigationGestures = false   // 侧滑交给网页（开侧栏），不是浏览器后退
        wv.allowsLinkPreview = true

        let sv = wv.scrollView
        sv.contentInsetAdjustmentBehavior = .never
        sv.keyboardDismissMode = .interactive
        sv.decelerationRate = .normal
        sv.bounces = true
        sv.alwaysBounceVertical = false
        sv.refreshControl = nil

        wv.isOpaque = true
        wv.backgroundColor = .systemBackground
        wv.underPageBackgroundColor = .systemBackground
        sv.backgroundColor = .systemBackground

        return wv
    }
}
