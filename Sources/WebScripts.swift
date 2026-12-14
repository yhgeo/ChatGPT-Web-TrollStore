// WebScripts.swift
// 只放「低风险、不依赖 DOM 结构」的注入。551UK 那套按 aria-label / data-testid 改图标的做法
// 一改版就全废，这里不抄。
//
// viewport：WebView 现在从导航栏下方开始，不需要 viewport-fit=cover。
// 这里只确保 initial-scale=1 且禁止双指缩放，避免误触放大。
// touchCallout：关掉长按图片/链接弹出的系统菜单，换成 WKWebView 的原生预览。

import WebKit

enum WebScripts {

    static let viewport = WKUserScript(source: """
    (function () {
      var head = document.head || document.documentElement;
      if (!head) return;
      var m = document.querySelector('meta[name="viewport"]');
      if (!m) {
        m = document.createElement('meta');
        m.setAttribute('name', 'viewport');
        head.appendChild(m);
      }
      m.setAttribute('content',
        'width=device-width, initial-scale=1.0, maximum-scale=1.0, user-scalable=no');
    })();
    """, injectionTime: .atDocumentStart, forMainFrameOnly: true)

    static let touchCallout = WKUserScript(source: """
    (function () {
      var s = document.createElement('style');
      s.textContent = 'img,a{-webkit-touch-callout:none}';
      (document.head || document.documentElement).appendChild(s);
    })();
    """, injectionTime: .atDocumentEnd, forMainFrameOnly: true)
}
