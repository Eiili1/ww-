import SwiftUI

@main
struct WCarApp: App {
    @UIApplicationDelegateAdaptor(RadarAppDelegate.self) private var appDelegate
    @StateObject private var state = AppState()
    init() {
        // 后台行程记录已开启的话，冷启动/被系统唤醒时恢复记录
        TripRecorder.shared.resume()
    }
    var body: some Scene {
        WindowGroup {
            ContentView().environmentObject(state)
        }
    }
}
