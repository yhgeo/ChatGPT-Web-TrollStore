// WebScripts.swift
// 三条注入，都放在 documentStart，早于 ChatGPT 自己的 JS：
//   viewport  —— 固定缩放，禁双指放大
//   touchCallout —— 关掉长按图片/链接的系统菜单，换 WKWebView 原生预览
//   modelBadge —— 抓 fetch 请求体里的 model 字段，在底部弹一个 3.5 秒的小标签
//
// 为什么抓请求体而不是响应：ChatGPT 的 /backend-api/conversation 是 SSE 流式响应，
// 解析成本高；而请求体是一段完整 JSON，里面就有本次会话用的 model slug。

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
    """, injectionTime: .atDocumentStart, forMainFrameOnly: true)

    /// 显示当前模型。free 账号没有模型选择器，界面上看不到用的哪个，
    /// 这里从每次发送的请求体里把 model 抓出来，底部弹 3.5 秒。
    static let modelBadge = WKUserScript(source: """
    (function () {
      if (window.__cgModelBadge) return;
      window.__cgModelBadge = true;

      var badge = null, timer = null;

      function ensure() {
        if (badge && badge.parentNode) return badge;
        badge = document.createElement('div');
        badge.id = 'cg-model-badge';
        badge.style.cssText = [
          'position:fixed',
          'left:50%',
          'transform:translateX(-50%)',
          'bottom:calc(env(safe-area-inset-bottom) + 128px)',
          'z-index:2147483647',
          'padding:5px 12px',
          'border-radius:12px',
          'font:600 11px -apple-system,BlinkMacSystemFont,sans-serif',
          'letter-spacing:.2px',
          'background:rgba(0,0,0,.68)',
          'color:#fff',
          'pointer-events:none',
          'opacity:0',
          'transition:opacity .22s ease',
          '-webkit-backdrop-filter:blur(8px)',
          'backdrop-filter:blur(8px)'
        ].join(';');
        (document.body || document.documentElement).appendChild(badge);
        return badge;
      }

      function show(model) {
        if (!model || typeof model !== 'string') return;
        var b = ensure();
        b.textContent = model;
        b.style.opacity = '1';
        clearTimeout(timer);
        timer = setTimeout(function () { b.style.opacity = '0'; }, 3500);
      }

      function pick(obj) {
        if (!obj || typeof obj !== 'object') return;
        if (typeof obj.model === 'string') return obj.model;
        if (typeof obj.model_slug === 'string') return obj.model_slug;
      }

      var raw = window.fetch;
      if (typeof raw === 'function') {
        window.fetch = function (input, init) {
          try {
            var body = init && init.body;
            if (typeof body === 'string' && body.indexOf('model') >= 0 && body.length < 200000) {
              var m = pick(JSON.parse(body));
              if (m) show(m);
            }
          } catch (e) {}
          return raw.apply(this, arguments);
        };
      }

      // 兜底：页面就绪后问一次当前默认模型，free 账号也能拿到
      function probeDefault() {
        try {
          fetch('/backend-api/models', { credentials: 'include' })
            .then(function (r) { return r.ok ? r.json() : null; })
            .then(function (d) {
              if (!d) return;
              var m = d.default_model_slug;
              if (!m && d.models && d.models.length) m = d.models[0].slug;
              if (m) show(m);
            })
            .catch(function () {});
        } catch (e) {}
      }

      if (document.readyState === 'complete') setTimeout(probeDefault, 1500);
      else window.addEventListener('load', function () { setTimeout(probeDefault, 1500); });
    })();
    """, injectionTime: .atDocumentStart, forMainFrameOnly: true)
}
