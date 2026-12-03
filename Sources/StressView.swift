import SwiftUI

/// 压力：把常见的「写法看着对但会出事」的场景集中起来
///
/// **注意：这里没有一句 `fatalError` / `abort()` / 故意 `sleep`。**
/// 每一条都是真实项目里常见的朴素写法，问题出在写法本身：
///   - 大 JSON 一次解析
///   - 正则回溯爆炸
///   - 边遍历边删数组元素
///   - 主线程等信号量
///   - 递归没有深度上限
///
/// 这些崩了，日志才有参考价值 —— 你能对照源码知道是哪一行。
struct StressView: View {
    @State private var log: [String] = []
    @State private var busy = false
    @State private var recursionDepth = 500

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button("解析 50 万条 JSON") { bigJSON(500_000) }
                    Button("解析 200 万条 JSON") { bigJSON(2_000_000) }
                } header: {
                    Text("大 JSON")
                }

                Section {
                    Button("正则匹配（安全模式）") { regex(safe: true) }
                    Button("正则匹配（灾难回溯）") { regex(safe: false) }
                } header: {
                    Text("正则")
                } footer: {
                    Text("灾难回溯是真实事故来源：一个看似无害的量词嵌套，遇到长字符串会指数级回溯，主线程卡死被看门狗杀掉。")
                }

                Section {
                    Button("边遍历边删（错误写法）") { mutateWhileIterating() }
                } header: {
                    Text("集合")
                } footer: {
                    Text("经典的 index out of range。真实项目里常出现在「筛选后原地删除」这类逻辑里。")
                }

                Section {
                    Button("主线程等信号量（2 秒超时）") { semaphoreOnMain() }
                } header: {
                    Text("线程")
                } footer: {
                    Text("主线程上 wait 一个在后台完成的信号量 —— 如果后台任务也要主线程，就是死锁。卡死超过 250ms 就是卡顿，超过限制被看门狗杀掉。")
                }

                Section {
                    Stepper("递归深度：\(recursionDepth)", value: $recursionDepth,
                            in: 100...20000, step: 100)
                    Button("跑一次递归") { recurse(recursionDepth) }
                } header: {
                    Text("递归")
                } footer: {
                    Text("没有深度保护的递归。深度够大时栈溢出，就是 SIGSEGV —— 这也是真实代码里常见的（解析嵌套 JSON / 树形结构）。")
                }

                Section {
                    Button("创建 5 万个字符串") { manyStrings(50_000) }
                    Button("清空日志") { log = [] }
                } header: {
                    Text("其它")
                }

                if !log.isEmpty {
                    Section {
                        ForEach(Array(log.enumerated()), id: \.offset) { _, l in
                            Text(l)
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(.secondary)
                        }
                    } header: {
                        Text("执行记录（\(log.count)）")
                    }
                }
            }
            .navigationTitle("压力")
            .overlay {
                if busy {
                    ProgressView("跑…").padding(24)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
                }
            }
        }
    }

    private func add(_ s: String) {
        log.insert("[\(Date().formatted(date: .omitted, time: .standard))] \(s)", at: 0)
        if log.count > 200 { log.removeLast(log.count - 200) }
    }

    // MARK: - 大 JSON

    /// 造一个大 JSON 再一次解析
    ///
    /// 朴素写法：`JSONSerialization.jsonObject` 一次性把所有东西建出来。
    /// 200 万条会在解析中间就吃满内存，被 jetsam 杀掉（报告里是
    /// termination.reason = memory / 或直接被 SIGKILL）。
    private func bigJSON(_ count: Int) {
        busy = true
        add("开始解析 \(count) 条")

        DispatchQueue.global(qos: .userInitiated).async {
            var arr: [[String: Any]] = []
            arr.reserveCapacity(count)
            for i in 0..<count {
                arr.append([
                    "id": i,
                    "name": "item-\(i)",
                    "value": Double(i) * 1.5,
                    "tags": ["a", "b", "c"],
                ])
            }

            guard let data = try? JSONSerialization.data(withJSONObject: arr) else {
                DispatchQueue.main.async { busy = false; add("构造失败") }
                return
            }

            let mb = Double(data.count) / 1024 / 1024
            DispatchQueue.main.async { add("JSON 大小 \(String(format: "%.1f", mb)) MB，开始解析") }

            let t0 = Date()
            // 一次性解析，没有流式处理
            let obj = try? JSONSerialization.jsonObject(with: data)
            let n = (obj as? [[String: Any]])?.count ?? -1
            let dt = Date().timeIntervalSince(t0)

            DispatchQueue.main.async {
                busy = false
                add("解析完成 \(n) 条，耗时 \(String(format: "%.2f", dt))s")
            }
        }
    }

    // MARK: - 正则

    /// 灾难回溯 vs 安全写法
    ///
    /// 危险模式：`(a+)+$` 对 "aaaa...ab" 会指数级回溯。
    /// 真实事故里常见的是邮箱/URL 校验用了嵌套量词。
    private func regex(safe: Bool) {
        busy = true
        add(safe ? "正则（安全）" : "正则（灾难回溯）")

        DispatchQueue.global(qos: .userInitiated).async {
            let input = String(repeating: "a", count: safe ? 60 : 30) + "b"
            let pattern = safe ? "^a+b$" : "^(a+)+$"

            let t0 = Date()
            let re = try? NSRegularExpression(pattern: pattern)
            let m = re?.firstMatch(in: input,
                                   range: NSRange(input.startIndex..., in: input))
            let dt = Date().timeIntervalSince(t0)

            DispatchQueue.main.async {
                busy = false
                add("匹配\(m != nil ? "成功" : "失败")，耗时 \(String(format: "%.3f", dt))s（输入长度 \(input.count)）")
            }
        }
    }

    // MARK: - 集合边遍历边改

    /// 边遍历边删 —— index out of range 的经典来源
    ///
    /// 这段代码在真实项目里的样子通常是：
    ///   「把列表里不满足条件的元素删掉」
    /// 直觉上写 for-in + remove，实际会越界。
    private func mutateWhileIterating() {
        var arr = Array(0..<200)
        add("初始 \(arr.count) 个元素")

        var removed = 0
        // 朴素写法：边遍历边删
        for i in 0..<arr.count {
            if arr[i] % 2 == 0 {
                arr.remove(at: i)     // i 之后的所有元素前移，索引失效
                removed += 1
            }
        }
        add("删了 \(removed) 个，剩 \(arr.count) 个")
    }

    // MARK: - 主线程信号量

    /// 主线程 wait 一个信号量，而信号量在后台 signal
    ///
    /// 如果后台任务碰巧也要主队列，就是死锁。
    /// 这里故意让后台任务先 dispatch 到主队列 —— 这是真实代码里
    /// 「回调里再回主线程」的常见形状，一旦被同步等待就锁死。
    private func semaphoreOnMain() {
        add("主线程等信号量（最多 2 秒）")

        let sem = DispatchSemaphore(value: 0)
        DispatchQueue.global(qos: .userInitiated).async {
            // 后台任务要回主线程做事 —— 而主线程正在 wait
            DispatchQueue.main.async {
                NSLog("[BugBox] 后台回到主线程（可能永远执行不到）")
            }
            sem.signal()
        }

        let r = sem.wait(timeout: .now() + 2)
        add(r == .success ? "等到了" : "超时（主线程被阻塞了 2 秒）")
    }

    // MARK: - 递归

    /// 无深度保护的递归
    private func recurse(_ depth: Int) {
        add("递归深度 \(depth)")
        let r = depthSum(depth)
        add("返回 \(r)")
    }

    /// 朴素深度求和。每帧有几个局部变量，深度够大就栈溢出。
    private func depthSum(_ n: Int) -> Int {
        if n <= 0 { return 0 }
        var local = [Int](repeating: n, count: 8)   // 每帧占点栈
        local[0] = n
        return local[0] + depthSum(n - 1)
    }

    // MARK: - 字符串

    private func manyStrings(_ n: Int) {
        busy = true
        add("创建 \(n) 个字符串")

        DispatchQueue.global(qos: .userInitiated).async {
            var arr: [String] = []
            arr.reserveCapacity(n)
            for i in 0..<n {
                arr.append("item-\(i)-" + String(repeating: "x", count: 64))
            }
            let total = arr.reduce(0) { $0 + $1.utf8.count }

            DispatchQueue.main.async {
                busy = false
                add("共 \(ByteCountFormatter.string(fromByteCount: Int64(total), countStyle: .memory))")
            }
        }
    }
}
