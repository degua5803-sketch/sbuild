//
//  AppDelegate.swift
//  入口。拉起配置 → 建壳 → 起心跳与采集。
//

import UIKit

// 不用隐式合成的入口——显式写 main()，@main 要求类型提供 static main()。
// 这样 Xcode 16/26 两代编译器行为一致，不会因为 attribute 处理差异而报错。
@main
final class AppDelegate: UIResponder, UIApplicationDelegate {

    var window: UIWindow?

    static func main() {
        UIApplicationMain(CommandLine.argc, CommandLine.unsafeArgv,
                          nil, NSStringFromClass(AppDelegate.self))
    }

    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions:
                     [UIApplication.LaunchOptionsKey: Any]?) -> Bool {

        let win = UIWindow(frame: UIScreen.main.bounds)
        // 先给个白屏，配置拉回来再替换，避免闪黑
        let splash = UIViewController()
        splash.view.backgroundColor = .white
        win.rootViewController = splash
        win.makeKeyAndVisible()
        window = win

        ShellConfigLoader.fetch { [weak self] cfg in
            guard self != nil else { return }
            let shell = ShellViewController(config: cfg)
            UIView.transition(with: win, duration: 0.18,
                              options: .transitionCrossDissolve) {
                win.rootViewController = shell
            }
            Beacon.shared.startHeartbeat()
        }
        return true
    }
}
