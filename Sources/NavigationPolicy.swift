// NavigationPolicy.swift
// 来源：tt-P607/ChatGPT_Web (Apache-2.0)
// 作用：决定一个 URL 是留在 app 内、开外部浏览器、还是放行认证跳转。
// 关键：Google / Apple / Microsoft 的 OAuth 跳转必须留在 app 内，否则登录流程直接断在跳转那一步。

import Foundation
import WebKit

enum NavigationDecision {
    case allow
    case openExternally
    case block
}

struct NavigationPolicy {

    private let officialRoots = [
        "chatgpt.com", "openai.com", "oaistatic.com", "oaiusercontent.com",
        "auth0.com", "stripe.com", "statsig.com", "intercom.io", "sentry.io",
    ]

    private let authTerms = [
        "auth", "authorize", "login", "oauth", "signin", "sign-in", "sso",
        "session", "challenge", "accounts.google.com", "appleid.apple.com",
        "live.com", "client_id", "response_type", "redirect_uri",
        "code_challenge", "callback",
    ]

    func decision(for url: URL,
                  sourceURL: URL?,
                  isMainFrame: Bool,
                  navigationType: WKNavigationType) -> NavigationDecision {

        guard isMainFrame else { return .allow }

        switch (url.scheme ?? "").lowercased() {
        case "https":
            if isOfficial(url) { return .allow }
            if isAuthTransition(from: sourceURL, to: url) { return .allow }
            if navigationType == .linkActivated,
               !isAuthContext(url),
               !(sourceURL.map(isAuthContext) ?? false) {
                return .openExternally
            }
            // 其它 https（第三方资源、iframe 重定向）留在内部，避免误杀
            return .allow

        case "http":
            return isOfficial(url) ? .allow : .openExternally

        case "about", "blob":
            return .allow

        case "data", "file", "javascript":
            return .block

        case "mailto", "tel", "sms", "facetime", "maps":
            return .openExternally

        default:
            return .openExternally
        }
    }

    func isOfficial(_ url: URL) -> Bool {
        guard let h = host(url) else { return false }
        return officialRoots.contains { h == $0 || h.hasSuffix("." + $0) }
    }

    func isAuthContext(_ url: URL) -> Bool {
        let h = host(url) ?? ""
        let blob = (h + " " + url.path + " " + (url.query ?? "")).lowercased()
        return authTerms.contains { blob.contains($0) }
    }

    func isAuthTransition(from src: URL?, to dst: URL) -> Bool {
        guard let src, isOfficial(src) else { return false }
        return isAuthContext(src) || isAuthContext(dst)
    }

    private func host(_ url: URL) -> String? {
        url.host?.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))
    }
}
