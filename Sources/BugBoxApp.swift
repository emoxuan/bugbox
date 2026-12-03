import SwiftUI

@main
struct BugBoxApp: App {
    init() {
        // 这个 App 本身**不装任何崩溃捕获** ——
        // 它就是要当被测对象，崩溃捕获靠注入的 KSCrashTweak。
        // 如果 App 自己也装一套，两边会抢信号处理器，测出来的东西不可信。
        NSLog("[BugBox] launched, version %@",
              Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?")
    }

    var body: some Scene {
        WindowGroup {
            RootView()
        }
    }
}

struct RootView: View {
    var body: some View {
        TabView {
            ImageWallView()
                .tabItem { Label("图墙", systemImage: "photo.on.rectangle") }

            NotesView()
                .tabItem { Label("笔记", systemImage: "note.text") }

            FilesView()
                .tabItem { Label("文件", systemImage: "folder") }

            StressView()
                .tabItem { Label("压力", systemImage: "flame") }

            DeviceView()
                .tabItem { Label("设备", systemImage: "cpu") }
        }
    }
}
