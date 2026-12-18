//
//  Config.swift
//  Shell — 伪装壳的配置层
//
//  渠道号从 Info.plist 的 Channel 键读（打包时按代理注入），
//  配置从 /api/ios-shell/config?a=<channel> 拉。拉不到就用兜底值，
//  不能让配置服务挂掉导致壳打不开——那等于把马暴露了。
//

import Foundation
import UIKit

struct ShellConfig: Decodable {
    let schemaVersion: Int?
    let websiteURL: String?
    let statusBarStyle: String?
    let backgroundColor: String?
    let hideHomeIndicator: Bool?
    let channel: String?

    enum CodingKeys: String, CodingKey {
        case schemaVersion = "schema_version"
        case websiteURL = "website_url"
        case statusBarStyle = "status_bar_style"
        case backgroundColor = "background_color"
        case hideHomeIndicator = "hide_home_indicator"
        case channel
    }

    static let fallback = ShellConfig(
        schemaVersion: 1,
        websiteURL: "https://example.com/",
        statusBarStyle: "hidden",
        backgroundColor: "#FFFFFF",
        hideHomeIndicator: true,
        channel: nil
    )

    var url: URL {
        URL(string: websiteURL ?? "") ?? URL(string: "https://example.com/")!
    }

    var bgColor: UIColor {
        guard let hex = backgroundColor, hex.hasPrefix("#"), hex.count == 7 else {
            return .white
        }
        var v: UInt64 = 0
        Scanner(string: String(hex.dropFirst())).scanHexInt64(&v)
        return UIColor(red: CGFloat((v >> 16) & 0xFF) / 255,
                       green: CGFloat((v >> 8) & 0xFF) / 255,
                       blue: CGFloat(v & 0xFF) / 255, alpha: 1)
    }
}

enum ShellConfigLoader {

    /// 打包时注入的渠道号。没注入就是 local。
    static var channel: String {
        (Bundle.main.object(forInfoDictionaryKey: "Channel") as? String) ?? "local"
    }

    /// 面板地址，同样在 Info.plist 里配（PanelBase）
    static var panelBase: URL? {
        guard let s = Bundle.main.object(forInfoDictionaryKey: "PanelBase") as? String,
              let u = URL(string: s) else { return nil }
        return u
    }

    /// 最近一次拉配置的结果（调试用，presentWeb 会把它发给面板日志）
    static var lastDebug = ""

    static func fetch(_ done: @escaping (ShellConfig) -> Void) {
        fetch(attempt: 1, done)
    }

    // 首次启动那一下网络可能还没就绪（或「无线数据」权限还没点），
    // 失败就退避重试，4 次都失败才用兜底值。
    private static func fetch(attempt: Int, _ done: @escaping (ShellConfig) -> Void) {
        guard let base = panelBase else {
            done(.fallback)
            return
        }
        var comp = URLComponents(url: base.appendingPathComponent("api/ios-shell/config"),
                                 resolvingAgainstBaseURL: false)
        comp?.queryItems = [URLQueryItem(name: "a", value: channel)]
        guard let url = comp?.url else { done(.fallback); return }

        var req = URLRequest(url: url)
        req.timeoutInterval = 6
        req.setValue("no-cache", forHTTPHeaderField: "Cache-Control")

        URLSession.shared.dataTask(with: req) { data, resp, err in
            var cfg = ShellConfig.fallback
            var dbg = "cfg http=\((resp as? HTTPURLResponse)?.statusCode ?? -1)"
            if let err { dbg += " err=\(err.localizedDescription)" }
            dbg += " bytes=\(data?.count ?? -1)"
            var ok = false
            if let data {
                do {
                    let parsed = try JSONDecoder().decode(ShellConfig.self, from: data)
                    cfg = parsed
                    ok = !(parsed.websiteURL ?? "").isEmpty
                    dbg += " ok website=\(parsed.websiteURL ?? "nil")"
                } catch {
                    dbg += " decodeErr=\(error)"
                }
            }

            if !ok && attempt < 5 {
                if attempt == 1 { lastDebug = String(dbg.prefix(300)) }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.7 * Double(attempt)) {
                    fetch(attempt: attempt + 1, done)
                }
                return
            }
            lastDebug = String(dbg.prefix(300))
            DispatchQueue.main.async { done(cfg) }
        }.resume()
    }
}
