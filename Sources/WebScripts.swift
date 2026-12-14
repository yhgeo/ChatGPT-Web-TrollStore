// WebScripts.swift
// 只放「低风险、不依赖 DOM 结构」的注入。551UK 那套按 aria-label / data-testid 改图标的做法
// 一改版就全废，这里不抄。
//
// viewport：网页默认给了 width=device-width，但缺 viewport-fit=cover，
// 导致刘海区域不参与布局，ChatGPT 的顶栏会往下缩一截。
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
        'width=device-width, initial-scale=1.0, viewport-fit=cover, maximum-scale=1.0');
    })();
    """, injectionTime: .atDocumentEnd, forMainFrameOnly: true)

    static let touchCallout = WKUserScript(source: """
    (function () {
      var s = document.createElement('style');
      s.textContent = 'img,a{-webkit-touch-callout:none}';
      (document.head || document.documentElement).appendChild(s);
    })();
    """, injectionTime: .atDocumentEnd, forMainFrameOnly: true)
}
