import SwiftUI
import BackgroundTasks
import UserNotifications
import AppIntents

final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey:Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        BGTaskScheduler.shared.register(forTaskWithIdentifier:Model.taskID, using:.main) { task in
            let work = Task { @MainActor in
                let ok = await Model.shared.background()
                task.setTaskCompleted(success:ok && !Task.isCancelled)
            }
            task.expirationHandler = { work.cancel() }
        }
        return true
    }
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner,.list,.sound]
    }
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            didReceive response: UNNotificationResponse) async {
        await MainActor.run {
            Model.shared.route = 0
            Model.shared.filter = 1
        }
        _ = await Model.shared.refresh()
    }
}

@main
struct BitChargeApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) var delegate
    @Environment(\.scenePhase) private var phase
    @StateObject private var model = Model.shared
    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(model)
                .task(id:phase) {
                    if phase == .background { model.schedule() }
                    guard phase == .active else { return }
                    await model.foreground()
                    while !Task.isCancelled {
                        do { try await Task.sleep(nanoseconds:5_000_000_000) } catch { return }
                        await model.tick()
                    }
                }
        }
    }
}

struct QueryVacancies: AppIntent {
    static var title: LocalizedStringResource = "查询北理充电空位"
    static var description = IntentDescription("查询关注设备并返回空位数量，不发送飞书消息。")
    @MainActor func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        let model = Model.shared
        let ok = await model.refresh(notify:false)
        let result = ok ? model.summary : "暂时没有可核实的数据"
        return .result(value:result, dialog:"\(result)")
    }
}

struct CheckVacancies: AppIntent {
    static var title: LocalizedStringResource = "检查北理充电并按设置提醒"
    static var description = IntentDescription("适合添加到个人定时自动化。遵循监测开关、免打扰时间和提醒去重规则。")
    @MainActor func perform() async throws -> some IntentResult & ReturnsValue<String> {
        let model = Model.shared
        guard model.watching else { return .result(value:"监测已暂停") }
        let ok = await model.refresh(force:true,notify:true)
        return .result(value:ok ? model.summary : "暂时没有可核实的数据")
    }
}

struct ChargeShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: QueryVacancies(), phrases: [
            "查询\(.applicationName)空位", "\(.applicationName)有空位吗"
        ],shortTitle:"查充电空位",systemImageName:"bolt.circle.fill")
        AppShortcut(intent: CheckVacancies(), phrases: [
            "检查\(.applicationName)并提醒"
        ],shortTitle:"检查并提醒",systemImageName:"bell.badge.fill")
    }
}
