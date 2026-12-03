import SwiftUI

/// 设备信息：把磁盘/内存/系统信息读出来
///
/// 顺带放一个「读共享目录」的入口 ——
/// 这是验证 KSCrashTweak 是否真的能写 `/var/mobile/Documents` 的最直接办法。
struct DeviceView: View {
    @State private var info: [InfoRow] = []
    @State private var tweakLog = ""
    @State private var reportCount = 0
    @State private var message = ""

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(info) { r in
                        HStack {
                            Text(r.key).font(.footnote)
                            Spacer()
                            Text(r.value)
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.trailing)
                        }
                    }
                } header: {
                    Text("环境")
                }

                Section {
                    HStack {
                        Text("KSCrashTweak 报告")
                        Spacer()
                        Text("\(reportCount) 份")
                            .font(.footnote)
                            .foregroundStyle(reportCount > 0 ? .green : .secondary)
                    }
                    Button("读插件日志") { readTweakLog() }
                    Button("刷新") { reload() }
                } header: {
                    Text("崩溃插件")
                } footer: {
                    Text("报告在 /var/mobile/Documents/KSCrashTweak/Reports/（KSCrash 写 .json）。这里能读到，说明 no-sandbox 生效了。")
                }

                if !tweakLog.isEmpty {
                    Section {
                        Text(tweakLog)
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                    } header: {
                        Text("tweak.log")
                    }
                }

                if !message.isEmpty {
                    Section { Text(message).font(.caption).foregroundStyle(.secondary) }
                }
            }
            .navigationTitle("设备")
            .onAppear(perform: reload)
        }
    }

    private func reload() {
        info = collect()
        countReports()
    }

    private func collect() -> [InfoRow] {
        var rows: [InfoRow] = []
        let dev = UIDevice.current
        let b = Bundle.main

        rows.append(InfoRow(key: "设备", value: dev.model))
        rows.append(InfoRow(key: "系统", value: "\(dev.systemName) \(dev.systemVersion)"))
        rows.append(InfoRow(key: "App 版本",
                            value: b.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"))
        rows.append(InfoRow(key: "Build",
                            value: b.infoDictionary?["CFBundleVersion"] as? String ?? "?"))
        rows.append(InfoRow(key: "Bundle ID", value: b.bundleIdentifier ?? "?"))
        rows.append(InfoRow(key: "设备族",
                            value: (b.infoDictionary?["UIDeviceFamily"] as? [Int])?
                                .map(String.init).joined(separator: ",") ?? "?"))

        // 屏幕
        let scene = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }.first
        if let s = scene?.screen {
            rows.append(InfoRow(key: "屏幕",
                                value: "\(Int(s.bounds.width))x\(Int(s.bounds.height)) @\(Int(s.scale))x"))
        }

        // 内存
        let totalMB = Double(ProcessInfo.processInfo.physicalMemory) / 1024 / 1024
        rows.append(InfoRow(key: "物理内存",
                            value: String(format: "%.0f MB", totalMB)))

        // 磁盘
        if let a = try? FileManager.default.attributesOfFileSystem(forPath: NSHomeDirectory()) {
            let free = (a[.systemFreeSize] as? NSNumber)?.int64Value ?? 0
            let total = (a[.systemSize] as? NSNumber)?.int64Value ?? 0
            rows.append(InfoRow(key: "磁盘可用",
                                value: ByteCountFormatter.string(fromByteCount: free, countStyle: .file)))
            rows.append(InfoRow(key: "磁盘总量",
                                value: ByteCountFormatter.string(fromByteCount: total, countStyle: .file)))
        }

        // 沙盒状态（能不能写共享目录）
        let shared = "/var/mobile/Documents/BugBoxProbe"
        var canWriteShared = false
        if (try? FileManager.default.createDirectory(atPath: shared,
                                                    withIntermediateDirectories: true)) != nil {
            let p = shared + "/probe"
            canWriteShared = FileManager.default.createFile(atPath: p, contents: Data())
            try? FileManager.default.removeItem(atPath: p)
            try? FileManager.default.removeItem(atPath: shared)
        }
        rows.append(InfoRow(key: "可写共享目录",
                            value: canWriteShared ? "是（no-sandbox 生效）" : "否（沙盒内）"))

        return rows
    }

    private func countReports() {
        let d = "/var/mobile/Documents/KSCrashTweak/Reports"
        let names = (try? FileManager.default.contentsOfDirectory(atPath: d)) ?? []
        reportCount = names.filter { $0.hasSuffix(".ips") || $0.hasSuffix(".json") }.count

        // 宿主沙盒里的也数一下
        let local = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("KSCrashTweak/Reports")
        let localNames = (try? FileManager.default.contentsOfDirectory(atPath: local.path)) ?? []
        let localCount = localNames.filter { $0.hasSuffix(".ips") || $0.hasSuffix(".json") }.count

        if reportCount == 0 && localCount > 0 {
            reportCount = localCount
            message = "报告在宿主沙盒里（共享目录写不进去）"
        }
    }

    private func readTweakLog() {
        // 两处都看：共享目录优先
        let candidates = [
            "/var/mobile/Documents/KSCrashTweak/tweak.log",
            FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("KSCrashTweak/tweak.log").path,
        ]

        for p in candidates {
            if let s = try? String(contentsOfFile: p, encoding: .utf8) {
                tweakLog = "路径: \(p)\n\n" + s
                return
            }
        }
        tweakLog = "读不到 tweak.log\n\n说明插件没注入，或者没写成功。"
    }
}

struct InfoRow: Identifiable {
    var id: String { key }
    let key: String
    let value: String
}
