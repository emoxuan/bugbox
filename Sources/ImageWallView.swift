import SwiftUI

/// 图墙：大量图片解码 + 高清大图
///
/// 为什么会崩：图片解码是最常见的崩溃源。
///   - 几十张 12MP 图同时解码 → 内存峰值高，容易 jetsam
///   - 用 UIImage(data:) 在主线程解码 → 卡死被看门狗杀
///   - 缩放没做降采样 → 一张 4000x3000 的图占 48 MB
/// 这些都是**真实写法会犯的错**，不是故意植入。
struct ImageWallView: View {
    @State private var items: [WallItem] = []
    @State private var generating = false
    @State private var message = "点「生成图墙」开始"
    @State private var columns = 3

    var body: some View {
        NavigationStack {
            ScrollView {
                if items.isEmpty {
                    VStack(spacing: 12) {
                        Image(systemName: "photo.stack")
                            .font(.system(size: 44))
                            .foregroundStyle(.secondary)
                        Text(message)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    .padding(40)
                } else {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4),
                                             count: columns),
                              spacing: 4) {
                        ForEach(items) { it in
                            TileView(item: it)
                        }
                    }
                    .padding(4)
                }
            }
            .navigationTitle("图墙")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Menu {
                        Button("生成 30 张（1080p）") { generate(count: 30, size: 1920) }
                        Button("生成 60 张（4K）") { generate(count: 60, size: 3840) }
                        Button("生成 120 张（原图不降采样）") { generate(count: 120, size: 4032) }
                        Divider()
                        Button("清空") { items = [] }
                    } label: {
                        Image(systemName: "plus.circle")
                    }
                    .disabled(generating)
                }
                ToolbarItem(placement: .navigationBarLeading) {
                    Menu {
                        ForEach(1...4, id: \.self) { c in
                            Button("\(c) 列") { columns = c }
                        }
                    } label: {
                        Image(systemName: "square.grid.3x3")
                    }
                }
            }
            .overlay {
                if generating {
                    ProgressView("生成中…")
                        .padding(20)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
                }
            }
        }
    }

    private func generate(count: Int, size: Int) {
        generating = true
        message = "生成 \(count) 张 \(size)px…"

        DispatchQueue.global(qos: .userInitiated).async {
            var result: [WallItem] = []

            for i in 0..<count {
                autoreleasepool {
                    let img = Self.makeImage(index: i, size: size)
                    if let data = img.jpegData(compressionQuality: 0.9) {
                        result.append(WallItem(id: i, data: data, pixelSize: size))
                    }
                }
            }

            DispatchQueue.main.async {
                items = result
                generating = false
                message = "共 \(result.count) 张"
            }
        }
    }

    /// 画一张带渐变的图
    static func makeImage(index: Int, size: Int) -> UIImage {
        let s = CGFloat(size)
        let fmt = UIGraphicsImageRendererFormat()
        fmt.scale = 1
        fmt.opaque = true

        return UIGraphicsImageRenderer(size: CGSize(width: s, height: s), format: fmt)
            .image { ctx in
                let hue = CGFloat(index % 24) / 24.0
                let c1 = UIColor(hue: hue, saturation: 0.7, brightness: 0.9, alpha: 1)
                let c2 = UIColor(hue: 1 - hue, saturation: 0.8, brightness: 0.5, alpha: 1)

                let colors = [c1.cgColor, c2.cgColor] as CFArray
                if let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                      colors: colors,
                                      locations: [0, 1]) {
                    ctx.cgContext.drawLinearGradient(
                        g,
                        start: .zero,
                        end: CGPoint(x: s, y: s),
                        options: [])
                }

                // 画点网格纹理，让压缩率别太高
                ctx.cgContext.setStrokeColor(UIColor.white.withAlphaComponent(0.15).cgColor)
                ctx.cgContext.setLineWidth(1)
                var x: CGFloat = 0
                while x < s {
                    ctx.cgContext.move(to: CGPoint(x: x, y: 0))
                    ctx.cgContext.addLine(to: CGPoint(x: x, y: s))
                    x += 8
                }
                ctx.cgContext.strokePath()

                let label = "\(index + 1)"
                let attrs: [NSAttributedString.Key: Any] = [
                    .font: UIFont.boldSystemFont(ofSize: s * 0.12),
                    .foregroundColor: UIColor.white,
                ]
                let str = NSAttributedString(string: label, attributes: attrs)
                let sz = str.size()
                str.draw(at: CGPoint(x: (s - sz.width) / 2, y: (s - sz.height) / 2))
            }
    }
}

struct WallItem: Identifiable {
    let id: Int
    let data: Data
    let pixelSize: Int
}

/// 单独的格子
///
/// 这里**没有做降采样** —— 直接 UIImage(data:) 全尺寸解码。
/// 这正是常见的性能陷阱：一张 4032x4032 的图解码后占 65 MB，
/// 一屏 20 个格子就是 1.3 GB，必然被系统杀掉。
struct TileView: View {
    let item: WallItem
    @State private var image: UIImage?

    var body: some View {
        GeometryReader { geo in
            Group {
                if let img = image {
                    Image(uiImage: img)
                        .resizable()
                        .aspectRatio(1, contentMode: .fill)
                } else {
                    Rectangle()
                        .fill(Color.secondary.opacity(0.15))
                        .overlay {
                            ProgressView().scaleEffect(0.6)
                        }
                }
            }
            .frame(width: geo.size.width, height: geo.size.width)
            .clipped()
            .onAppear {
                if image == nil {
                    // 在后台解码，但没降采样
                    DispatchQueue.global(qos: .userInitiated).async {
                        let img = UIImage(data: item.data)
                        DispatchQueue.main.async { image = img }
                    }
                }
            }
        }
        .aspectRatio(1, contentMode: .fit)
    }
}
