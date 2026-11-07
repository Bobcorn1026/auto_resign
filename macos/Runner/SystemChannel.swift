import Cocoa
import FlutterMacOS
import ServiceManagement
import UniformTypeIdentifiers
import UserNotifications

/// MethodChannel `auto_resign/system`: macOS services the Dart side needs.
///
/// Dart → native: `getLaunchAtLogin`, `setLaunchAtLogin(bool)`, `notify({title, body})`,
/// `pickIpa` (returns a path or nil), `setStatus({busy, tooltip})`, `showWindow`.
/// Native → Dart: `resignNow` (from the menu bar).
final class SystemChannel {
  private let channel: FlutterMethodChannel
  private weak var appDelegate: AppDelegate?

  init(messenger: FlutterBinaryMessenger, appDelegate: AppDelegate?) {
    channel = FlutterMethodChannel(name: "auto_resign/system", binaryMessenger: messenger)
    self.appDelegate = appDelegate
    channel.setMethodCallHandler { [weak self] call, result in
      self?.handle(call, result: result)
    }
  }

  func send(event: String) {
    channel.invokeMethod(event, arguments: nil)
  }

  private func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any]
    switch call.method {
    case "getLaunchAtLogin":
      result(SMAppService.mainApp.status == .enabled)
    case "setLaunchAtLogin":
      let enabled = call.arguments as? Bool ?? false
      do {
        if enabled {
          try SMAppService.mainApp.register()
          if SMAppService.mainApp.status == .requiresApproval {
            SMAppService.openSystemSettingsLoginItems()
          }
        } else {
          try SMAppService.mainApp.unregister()
        }
        result(SMAppService.mainApp.status == .enabled)
      } catch {
        result(FlutterError(code: "login_item", message: error.localizedDescription, details: nil))
      }
    case "notify":
      notify(title: args?["title"] as? String ?? "", body: args?["body"] as? String ?? "")
      result(nil)
    case "pickIpa":
      pickIpa(result: result)
    case "setStatus":
      appDelegate?.setStatus(
        busy: args?["busy"] as? Bool ?? false, tooltip: args?["tooltip"] as? String ?? "自動續簽")
      result(nil)
    case "showWindow":
      appDelegate?.showMainWindow()
      result(nil)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func notify(title: String, body: String) {
    let center = UNUserNotificationCenter.current()
    center.requestAuthorization(options: [.alert, .sound]) { granted, _ in
      guard granted else { return }
      let content = UNMutableNotificationContent()
      content.title = title
      content.body = body
      center.add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
    }
  }

  private func pickIpa(result: @escaping FlutterResult) {
    let panel = NSOpenPanel()
    panel.title = "選擇要加入的 .ipa"
    panel.allowsMultipleSelection = false
    panel.canChooseDirectories = false
    if let ipa = UTType(filenameExtension: "ipa") {
      panel.allowedContentTypes = [ipa]
    }
    NSApp.activate(ignoringOtherApps: true)
    panel.begin { response in
      result(response == .OK ? panel.url?.path : nil)
    }
  }
}
