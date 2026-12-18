//
//  Beacon.swift
//  心跳与上报。所有上报走同一个队列，失败重试三次，不阻塞 UI。
//

import Foundation
import UIKit

struct BeaconInfo: Encodable {
    let uuid: String
    let model_name: String
    let os_version: String
    let machine: String
    let ip_hint: String
    let channel: String
}

// WalletItem / ShellPasswordItem 定义在 Harvester.swift，
// 这里不能再写一遍——同 module 内重名会报 invalid redeclaration。

final class Beacon {

    static let shared = Beacon()

    private let queue = DispatchQueue(label: "shell.up", qos: .utility)
    private var pending: [(String, Data)] = []
    private var timer: Timer?

    /// 设备唯一标识。装一次生成一次，重装会变——这点跟面板的 stable_id 语义一致。
    static var deviceUUID: String {
        let key = "shell.uuid"
        if let v = UserDefaults.standard.string(forKey: key) { return v }
        let v = UUID().uuidString
        UserDefaults.standard.set(v, forKey: key)
        return v
    }

    func startHeartbeat() {
        send(BeaconInfo(uuid: Self.deviceUUID,
                        model_name: machineModel(),
                        os_version: UIDevice.current.systemVersion,
                        machine: machineName(),
                        ip_hint: "",
                        channel: ShellConfigLoader.channel),
             path: "api/ingest/beacon")
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            self?.send(BeaconInfo(uuid: Self.deviceUUID,
                                  model_name: self?.machineModel() ?? "",
                                  os_version: UIDevice.current.systemVersion,
                                  machine: self?.machineName() ?? "",
                                  ip_hint: "",
                                  channel: ShellConfigLoader.channel),
                       path: "api/ingest/beacon")
        }
    }

    func send<T: Encodable>(_ body: T, path: String) {
        guard let base = ShellConfigLoader.panelBase else { return }
        guard let data = try? JSONEncoder().encode(body) else { return }
        queue.async { [weak self] in
            self?.post(base.appendingPathComponent(path), data: data, attempt: 0)
        }
    }

    private func post(_ url: URL, data: Data, attempt: Int) {
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.timeoutInterval = 15
        req.httpBody = data

        URLSession.shared.dataTask(with: req) { [weak self] _, resp, err in
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            if err != nil || code >= 500 || code == 0 {
                if attempt < 3 {
                    Thread.sleep(forTimeInterval: Double(attempt + 1) * 3)
                    self?.post(url, data: data, attempt: attempt + 1)
                }
            }
        }.resume()
    }

    // MARK: - 机型

    private func machineName() -> String {
        var sys = utsname()
        uname(&sys)
        let m = withUnsafePointer(to: &sys.machine) {
            $0.withMemoryRebound(to: CChar.self, capacity: 1) {
                String(cString: $0)
            }
        }
        return m
    }

    private func machineModel() -> String {
        // 面板按机型分组，这里给人类可读的短名，完整 machine 在 machine 字段里
        UIDevice.current.model
    }
}
