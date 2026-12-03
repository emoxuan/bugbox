import SwiftUI

@main
struct BugBoxApp: App {
    init() {
        // 这个 App 本身**不装任何崩溃捕获** ——
        // 它就是要当被测对象，崩溃捕获靠注入的 KSCrashTweak。
        // 如果 App 自己也装一套，两边会抢信号处理器，测出来的东西不可信。
        NSLog("[BugBox] launched")
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
        }
    }
}
