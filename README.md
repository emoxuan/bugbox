# BugBox

一个**能真正用**的小工具，顺带用来测崩溃捕获插件（KSCrashTweak）。

## 它不是「故意崩溃的测试 App」

代码里**没有一句 `fatalError` / `abort()` / 故意 `sleep`**。

每个功能都是**真实项目里常见的那种写法** —— 朴素、看着没问题、能跑起来。
崩溃只来自于这些写法本身的边界：内存、栈、索引、并发、回溯。
这样测出来的日志才有参考价值：你能对照源码知道是哪一行。

## 五个模块

### 图墙

生成 30~120 张 1080p~4032px 的渐变图，`LazyVGrid` 铺开。

**问题出在没做降采样**：格子直接 `UIImage(data:)` 全尺寸解码。
一张 4032×4032 解码后约 65 MB，一屏 20 格就是 1.3 GB。

真实项目里就是忘了 `CGImageSourceCreateThumbnailAtIndex`。

### 笔记

生成 500 / 3000 / 10000 条笔记，带搜索框。

- 搜索对每条做 `lowercased().contains()` → 1 万条在主线程跑，卡顿明显
- 每行一个带 `.textSelection(.enabled)` 的 Text → iPad 上一次性布局太多行

### 文件

真实 IO：

| 操作 | 会出什么事 |
|---|---|
| 写 1 MB / 200 MB 文件 | 分块写，本身安全 |
| **并发写 20 个文件** | `DispatchGroup` + 各自 `createDirectory`，目录被删时有竞态 |
| **全部读进内存** | 没有大小检查、没有分批 → 目录有 200 MB 文件时必然超限 |

### 压力

五类真实陷阱，每一条都注明「真实项目里长什么样」：

| 项 | 写法 | 后果 |
|---|---|---|
| 大 JSON | 200 万条一次 `JSONSerialization` 解析 | 解析中途吃满内存，jetsam |
| 正则 | `^(a+)+$` 对长字符串 | 指数级回溯，主线程卡死被看门狗杀 |
| 集合 | `for i in 0..<arr.count` 里 `arr.remove(at: i)` | `index out of range` |
| 线程 | 主线程 `sem.wait()`，后台任务又要回主队列 | 死锁 |
| 递归 | 无深度保护，深度可调 20000 | 栈溢出 SIGSEGV |

正则那项做了**对照实验**：`^a+b$` 安全，`^(a+)+$` 灾难回溯。
同一份输入，能直接看出差别。

### 设备

内存 / 磁盘 / 屏幕 / 沙盒状态。

专门加了两个给插件用的检查：

- **可写共享目录** —— 直接判断 `/var/mobile/Documents` 能不能写，即 `no-sandbox` 有没有生效
- **KSCrashTweak 报告数** —— 数 `/var/mobile/Documents/KSCrashTweak/reports/*.ips`

注入插件后，这两项能立刻确认插件是不是真的在工作。

## 配合 KSCrashTweak 使用

1. TrollStore 装 BugBox
2. TrollFools 注入 `KSCrashTweak.dylib` 到 BugBox
3. 打开 BugBox，右下角出现瓢虫悬浮球
4. 去「压力」Tab 点几个按钮
5. 崩了之后重开 App → 点悬浮球 → 看报告

## 环境要求

- iOS 16.0+
- 必须 TrollStore 安装（需要 `no-sandbox`，否则悬浮球写不了共享目录）

## 构建

GitHub Actions 自动编译，产物发到 Release。

```bash
xcodegen generate
xcodebuild -project BugBox.xcodeproj -scheme BugBox \
           -configuration Release -destination 'generic/platform=iOS' archive
```

## 许可

MIT
