import SwiftUI

/// BugBox：一个用来**测崩溃插件**的普通小工具
///
/// 定位说明：
///   这不是「故意崩溃」的测试 App。
///   它是一个真实可用的小工具（记事 + 情绪打分 + 几个容易出问题的操作），
///   代码里**没有任何特意植入的崩溃或 sleep**。
///   崩溃只会来自正常的 bug —— 这样测出来的崩溃日志才有意义。
///
/// 为什么需要它：
///   要把 KSCrashTweak 注入进去，得有东西可测。
///   自己写的 App 崩溃了能对照源码，比拿别人的 App 猜要强。
struct ContentView: View {
    @StateObject private var store = Store()
    @State private var draft = ""
    @State private var score = 3
    @State private var busy = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack {
                        TextField("今天干了什么…", text: $draft)
                            .onSubmit(add)
                        Button("记一笔") { add() }
                            .disabled(draft.isEmpty)
                    }

                    HStack {
                        Text("状态")
                        Spacer()
                        ForEach(1...5, id: \.self) { i in
                            Button {
                                score = i
                            } label: {
                                Image(systemName: i <= score ? "star.fill" : "star")
                                    .foregroundStyle(i <= score ? .orange : .secondary)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                } header: {
                    Text("记录")
                }

                if store.items.isEmpty {
                    Section {
                        Text("还没有记录。随便写一条试试。")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                } else {
                    Section {
                        ForEach(store.items) { it in
                            VStack(alignment: .leading, spacing: 4) {
                                Text(it.text)
                                Text(it.date.formatted(date: .abbreviated, time: .shortened)
                                     + "  " + String(repeating: "★", count: it.score))
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .onDelete(perform: store.remove)
                    } header: {
                        Text("共 \(store.items.count) 条")
                    }
                }

                Section {
                    Button("重新载入数据") { store.reload() }
                    Button("清空全部", role: .destructive) { store.clear() }
                        .disabled(store.items.isEmpty)
                } header: {
                    Text("操作")
                } footer: {
                    Text("这些操作走的是真实的读写路径。如果 App 崩了，就是这里的问题。")
                }
            }
            .navigationTitle("BugBox")
        }
    }

    private func add() {
        let t = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        store.append(text: t, score: score)
        draft = ""
    }
}

// MARK: - 数据

struct Item: Identifiable, Codable {
    let id: UUID
    let text: String
    let score: Int
    let date: Date
}

/// 简单的 JSON 落盘
///
/// 这里特意用了**最朴素的实现**（每次全量重写、没有原子写保护），
/// 因为真实的小工具就是这么写的 —— 它会有并发、会有部分写入、
/// 会在数据损坏时读出 nil。这些正是崩溃的常见来源，但都不是「故意制造」。
@MainActor
final class Store: ObservableObject {
    @Published private(set) var items: [Item] = []

    private var url: URL {
        let dir = FileManager.default.urls(for: .documentDirectory,
                                           in: .userDomainMask)[0]
        return dir.appendingPathComponent("items.json")
    }

    init() { reload() }

    func reload() {
        guard let data = try? Data(contentsOf: url) else {
            items = []
            return
        }
        // 用 try? 吞掉解码错误 → 数据坏了就静默当空
        items = (try? JSONDecoder().decode([Item].self, from: data)) ?? []
    }

    func append(text: String, score: Int) {
        items.append(Item(id: UUID(), text: text, score: score, date: Date()))
        save()
    }

    func remove(at offsets: IndexSet) {
        items.remove(atOffsets: offsets)
        save()
    }

    func clear() {
        items = []
        save()
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(items) else { return }
        try? data.write(to: url)
    }
}

#Preview {
    ContentView()
}
