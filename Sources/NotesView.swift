import SwiftUI

/// 笔记：全文搜索 + Markdown 渲染 + 大量条目
///
/// 为什么会崩：
///   - 几千条笔记 + 每行一个可选中 Text → SwiftUI 一次性布局，内存爆
///   - 搜索时对整个数组做正则，主线程卡死 → 看门狗
///   - AttributedString(markdown:) 在超大文本上抛异常
struct NotesView: View {
    @State private var notes: [Note] = []
    @State private var query = ""
    @State private var selected: Note?
    @State private var busy = false

    private var filtered: [Note] {
        guard !query.isEmpty else { return notes }
        let q = query.lowercased()
        return notes.filter {
            $0.title.lowercased().contains(q) || $0.body.lowercased().contains(q)
        }
    }

    var body: some View {
        NavigationStack {
            Group {
                if notes.isEmpty {
                    VStack(spacing: 12) {
                        Image(systemName: "note.text")
                            .font(.system(size: 44))
                            .foregroundStyle(.secondary)
                        Text("还没有笔记")
                            .font(.headline)
                        Text("用右上角菜单批量生成")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                } else {
                    List(filtered) { n in
                        Button {
                            selected = n
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(n.title)
                                    .font(.subheadline.weight(.medium))
                                    .lineLimit(1)
                                Text(n.body)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(2)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                    .listStyle(.plain)
                }
            }
            .navigationTitle(notes.isEmpty ? "笔记" : "笔记（\(filtered.count)/\(notes.count)）")
            .searchable(text: $query, prompt: "搜标题或正文")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Menu {
                        Button("生成 500 条") { generate(500) }
                        Button("生成 3000 条") { generate(3000) }
                        Button("生成 10000 条") { generate(10000) }
                        Divider()
                        Button("清空", role: .destructive) { notes = [] }
                    } label: {
                        Image(systemName: "wand.and.stars")
                    }
                    .disabled(busy)
                }
            }
            .sheet(item: $selected) { n in
                NoteDetailView(note: n)
            }
            .overlay {
                if busy {
                    ProgressView("生成中…")
                        .padding(20)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
                }
            }
        }
    }

    private func generate(_ count: Int) {
        busy = true
        DispatchQueue.global(qos: .userInitiated).async {
            var arr: [Note] = []
            arr.reserveCapacity(count)

            let words = ["会议", "想法", "待办", "bug", "优化", "重构", "文档",
                         "设计", "测试", "上线", "复盘", "调研"]

            for i in 0..<count {
                let w = words[i % words.count]
                let title = "\(w) #\(i + 1)"
                // 正文长短不一，模拟真实笔记
                let repeatCount = (i % 7) + 1
                let body = Array(repeating: "这是第 \(i) 条笔记的内容，主题是\(w)。", count: repeatCount)
                    .joined(separator: " ")
                arr.append(Note(id: i, title: title, body: body))
            }

            DispatchQueue.main.async {
                notes = arr
                busy = false
            }
        }
    }
}

struct Note: Identifiable {
    let id: Int
    let title: String
    let body: String
}

/// 详情：Markdown 渲染
///
/// 这里用 AttributedString(markdown:) 直接渲染 ——
/// 大文本时会慢；格式不合法会抛（用 try 兜住，但真实项目常漏）。
struct NoteDetailView: View {
    let note: Note
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text(note.title).font(.title3.bold())
                    Text(note.body)
                        .font(.body)
                        .textSelection(.enabled)

                    Divider()

                    Text("渲染 Markdown 版本")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(markdown)
                        .font(.body)
                }
                .padding()
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .navigationTitle("详情")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("关闭") { dismiss() }
                }
            }
        }
    }

    private var markdown: AttributedString {
        let md = "**\(note.title)**\n\n\(note.body)\n\n- 列表项 A\n- 列表项 B\n"
        return (try? AttributedString(markdown: md)) ?? AttributedString(md)
    }
}
