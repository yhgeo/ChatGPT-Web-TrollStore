// main.swift
// 纯 UIKit 生命周期：没有 UIApplicationSceneManifest 时走 AppDelegate + window 这条经典路径。
// 不用 SwiftUI，避免 @ObservedObject 驱动 WebView 重建。

import UIKit

@main
final class AppDelegate: UIResponder, UIApplicationDelegate {

    var window: UIWindow?

    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        let w = UIWindow(frame: UIScreen.main.bounds)
        w.rootViewController = WebViewController()
        w.makeKeyAndVisible()
        window = w
        return true
    }
}
