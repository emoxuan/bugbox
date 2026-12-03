import SwiftUI

/// 文件：真实读写 + 大文件 + 并发写
///
/// 为什么会崩：
///   - 大文件一次性读进内存 → OOM
///   - 多线程同时写同一个文件 → 内容交叉损坏，读的时候解码崩
///   - 删除后仍持有旧 URL → 读已删除文件
struct FilesView: View {
    @State private var files: [FileMeta] = []
    @State private var message = ""
    @State private var busy = false

    private var dir: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("BugBoxFiles", isDirectory: true)
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button("刷新列表") { reload() }
                    Button("写一个小文件（1 MB）") { writeFile(sizeMB: 1) }
                    Button("写一个大文件（200 MB）") { writeFile(sizeMB: 200) }
                    Button("并发写 20 个文件（同目录）") { concurrentWrite() }
                    Button("全部读进内存") { readAllIntoMemory() }
                } header: {
                    Text("操作")
                } footer: {
                    Text("这些都是真实会被用到的读写。大文件、并发、删除后重读，都会暴露问题。")
                }

                Section {
                    if files.isEmpty {
                        Text("目录是空的").font(.footnote).foregroundStyle(.secondary)
                    } else {
                        ForEach(files) { f in
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(f.name).font(.subheadline)
                                    Text(ByteCountFormatter.string(fromByteCount: f.size,
                                                                   countStyle: .file))
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Text(f.state).font(.caption2).foregroundStyle(.secondary)
                            }
                        }
                        .onDelete { idx in
                            for i in idx { delete(files[i]) }
                        }
                    }
                } header: {
                    Text("目录：\(files.count) 个")
                }

                if !message.isEmpty {
                    Section {
                        Text(message)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .navigationTitle("文件")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        nuke()
                    } label: {
                        Image(systemName: "trash")
                    }
                }
            }
            .overlay {
                if busy {
                    ProgressView().padding(24)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
                }
            }
            .onAppear(perform: reload)
        }
    }

    // MARK: - 操作

    private func reload() {
        let fm = FileManager.default
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)

        let names = (try? fm.contentsOfDirectory(atPath: dir.path)) ?? []
        files = names.compactMap { n in
            let p = dir.appendingPathComponent(n)
            guard let a = try? fm.attributesOfItem(atPath: p.path) else { return nil }
            return FileMeta(name: n,
                            size: (a[.size] as? NSNumber)?.int64Value ?? 0,
                            state: "就绪")
        }
        .sorted { $0.name < $1.name }
    }

    private func writeFile(sizeMB: Int) {
        busy = true
        let target = dir.appendingPathComponent("big-\(sizeMB)MB-\(Int(Date().timeIntervalSince1970)).bin")

        DispatchQueue.global(qos: .userInitiated).async {
            let fm = FileManager.default
            try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
            fm.createFile(atPath: target.path, contents: nil)

            // 分块写，避免一次分配 200 MB 的 Data
            guard let h = FileHandle(forWritingAtPath: target.path) else {
                DispatchQueue.main.async { busy = false; message = "打不开文件" }
                return
            }
            defer { try? h.close() }

            let chunk = Data(repeating: 0x42, count: 1024 * 1024)
            for _ in 0..<sizeMB {
                try? h.write(contentsOf: chunk)
            }
            try? h.synchronize()

            DispatchQueue.main.async {
                busy = false
                message = "已写 \(sizeMB) MB"
                reload()
            }
        }
    }

    /// 并发写同一目录的多个文件
    ///
    /// 真实项目里常这么干（批量导出、批量保存）。
    /// 问题在于：没有串行化 + 每个任务各自 createDirectory，
    /// 目录刚被删时会有竞态。
    private func concurrentWrite() {
        busy = true
        let group = DispatchGroup()
        let fm = FileManager.default
        let d = dir

        for i in 0..<20 {
            DispatchQueue.global(qos: .userInitiated).async(group: group) {
                try? fm.createDirectory(at: d, withIntermediateDirectories: true)
                let u = d.appendingPathComponent("concurrent-\(i).txt")
                let s = String(repeating: "第 \(i) 个文件的数据。\n", count: 500)
                try? s.write(to: u, atomically: false, encoding: .utf8)
            }
        }

        group.notify(queue: .main) {
            busy = false
            message = "并发写完成"
            reload()
        }
    }

    /// 把目录里所有文件读进内存
    ///
    /// 这一条最容易触发 jetsam：目录里如果有 200 MB 的文件，
    /// 一次全读进来必然超限。
    private func readAllIntoMemory() {
        busy = true
        let d = dir

        DispatchQueue.global(qos: .userInitiated).async {
            let fm = FileManager.default
            let names = (try? fm.contentsOfDirectory(atPath: d.path)) ?? []

            var total = 0
            var buffers: [Data] = []

            for n in names {
                let p = d.appendingPathComponent(n)
                // 没有大小检查，没有分批
                if let data = try? Data(contentsOf: p) {
                    total += data.count
                    buffers.append(data)
                }
            }

            DispatchQueue.main.async {
                busy = false
                message = "读了 \(buffers.count) 个文件，共 "
                    + ByteCountFormatter.string(fromByteCount: Int64(total), countStyle: .file)
                reload()
            }
        }
    }

    private func delete(_ f: FileMeta) {
        try? FileManager.default.removeItem(at: dir.appendingPathComponent(f.name))
        reload()
    }

    private func nuke() {
        try? FileManager.default.removeItem(at: dir)
        reload()
        message = "已清空目录"
    }
}

struct FileMeta: Identifiable {
    var id: String { name }
    let name: String
    let size: Int64
    let state: String
}
