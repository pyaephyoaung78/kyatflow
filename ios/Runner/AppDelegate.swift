import Flutter
import UIKit
import UserNotifications

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    guard let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "KyatFlowBills") else { return }
    let channel = FlutterMethodChannel(name: "kyatflow/bills", binaryMessenger: registrar.messenger())
    let center = UNUserNotificationCenter.current()
    channel.setMethodCallHandler { call, result in
      switch call.method {
      case "request":
        center.requestAuthorization(options: [.alert, .sound]) { granted, _ in
          DispatchQueue.main.async { result(granted) }
        }
      case "schedule":
        guard let args = call.arguments as? [String: Any],
              let times = args["times"] as? [NSNumber], let body = args["body"] as? String else {
          result(FlutterError(code: "arguments", message: "Invalid reminders", details: nil))
          return
        }
        center.removePendingNotificationRequests(withIdentifiers: (0..<60).map { "bill-\($0)" })
        for (index, time) in times.prefix(60).enumerated() {
          let date = Date(timeIntervalSince1970: time.doubleValue / 1000)
          guard date > Date() else { continue }
          let parts = Calendar.current.dateComponents([.year,.month,.day,.hour,.minute], from: date)
          let content = UNMutableNotificationContent()
          content.title = "Kyat Flow"
          content.body = body
          content.sound = .default
          let trigger = UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)
          center.add(UNNotificationRequest(identifier: "bill-\(index)", content: content, trigger: trigger))
        }
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }
}
