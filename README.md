# ChatGPT Web · TrollStore

ChatGPT 网页端（chatgpt.com）的 iOS 壳，给 iOS 16.6 巨魔用户用。

原生客户端 1.2026.x 要求 iOS 17.0，硬链了 `Symbols.framework` 和 Swift 6 的 runtime 入口
（`_swift_getTypeByMangledNameInContext2` 等），iOS 16.6 的 libswiftCore(5.9) 里没有，补 shim 也救不回来。
网页端走服务端渲染，模型能力、工具、记忆、GPTs 全都在，缺的只是推送/分享扩展/小组件这一层系统集成。

## 架构（v1.1 重写）

第一版用 SwiftUI 写，滚动明显掉帧。三个原因，全部去掉：

| 问题 | 后果 | 现在 |
|---|---|---|
| `@ObservedObject` + `updateUIView` | SwiftUI 每帧重建 WebView 包装层 | 纯 UIKit，无 SwiftUI 链接 |
| `isOpaque = false` | 强制每帧图层合成 | `isOpaque = true` |
| `estimatedProgress` → `@Published` | 整棵视图树重建 | `UIProgressView` 直接吃 KVO |

同时修掉一个更严重的问题：旧版的链接过滤会把 Google / Apple 的 OAuth 跳转当外链拦掉，登录直接断。
现在用 `NavigationPolicy` 判定认证上下文，OAuth 留在 app 内，只有真正的第三方链接才交给 Safari。

## 功能

- WKWebView 全屏加载 chatgpt.com，登录态与 cookie 持久化（`WKWebsiteDataStore.default()`）
- 底部工具条：后退 / 前进 / 刷新 / 菜单（回首页、清缓存重载）
- 顶部细进度条
- 网页 `<input type=file>` 弹出「照片图库 / 文件」二选一，走 PHPicker + UIDocumentPicker
- `WKDownload` 接管附件与导出文件，完成后弹系统 Share Sheet
- Web Content Process 被系统回收后自动重载
- 下拉刷新（UIRefreshControl）、左右滑动前进后退、交互式键盘收起
- 外链用系统 Safari 打开，站内链接留在壳里
- JS alert / confirm / prompt 全部转成原生弹窗
- 深色模式跟随系统
- 支持语音（WebRTC，需麦克风权限）、内联视频播放
- 加载失败显示原因 + 重试

## 来源

`Sources/NavigationPolicy.swift` 与 `Sources/WebViewFactory.swift` 的骨架来自
[tt-P607/ChatGPT_Web](https://github.com/tt-P607/ChatGPT_Web)（Apache-2.0），
按其认证流程判定与 WebView 配置思路重写并注释。其余部分为本项目实现。

## 编译

macOS（CI 走这条）：

```bash
SDK=$(xcrun --sdk iphoneos --show-sdk-path)
xcrun --sdk iphoneos swiftc -target arm64-apple-ios16.0 -sdk "$SDK" \
  -swift-version 5 -parse-as-library -O -whole-module-optimization \
  -o ChatGPTWeb Sources/main.swift
./scripts/pack.sh ChatGPTWeb
```

没有 .xcodeproj，没有 CocoaPods，没有 SPM。一个 `swiftc` 调用出 `MH_EXECUTE`，脚本拼 Payload 压 zip。

## 安装

TrollStore → 加号 → `ChatGPTWeb.tipa` → Install。

Bundle ID `com.zhudong.chatgptweb`，和官方 `com.openai.chat` 不冲突，可以共存。

## 已知差异

| | 本壳 | 官方客户端 |
|---|---|---|
| 模型 / 工具 / 记忆 / GPTs | 一致（服务端） | 一致 |
| 推送通知 | 无 | 有 |
| 分享扩展 | 无 | 有 |
| 快捷指令 / Siri / 小组件 | 无 | 有 |
| CarPlay / HealthKit | 无 | 有 |
| 语音后台持续 | 切走即断 | 支持 |
| 离线会话 | 无 | 有 |
