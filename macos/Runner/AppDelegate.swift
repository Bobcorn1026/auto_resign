import Cocoa
import FlutterMacOS

@main
class AppDelegate: FlutterAppDelegate {
  private var statusItem: NSStatusItem?
  /// Set by MainFlutterWindow once the Flutter engine exists.
  var systemChannel: SystemChannel?
  private var launchedAsLoginItem = false

  override func applicationWillFinishLaunching(_ notification: Notification) {
    let event = NSAppleEventManager.shared().currentAppleEvent
    launchedAsLoginItem =
      event?.eventID == kAEOpenApplication
      && event?.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue
        == keyAELaunchedAsLogInItem
    super.applicationWillFinishLaunching(notification)
  }

  override func applicationDidFinishLaunching(_ notification: Notification) {
    setUpStatusItem()
    if launchedAsLoginItem {
      mainFlutterWindow?.orderOut(nil)
    } else {
      showMainWindow()
    }
  }

  // Closing the window only hides it; the app keeps running in the menu bar.
  override func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
    return false
  }

  override func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool)
    -> Bool
  {
    showMainWindow()
    return true
  }

  override func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
    return true
  }

  // MARK: - Menu bar

  private func setUpStatusItem() {
    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    let menu = NSMenu()
    menu.addItem(withTitle: "打開自動續簽", action: #selector(openWindow), keyEquivalent: "")
    menu.addItem(withTitle: "立即續簽全部", action: #selector(resignNow), keyEquivalent: "")
    menu.addItem(.separator())
    menu.addItem(withTitle: "結束", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
    for menuItem in menu.items where menuItem.action != #selector(NSApplication.terminate(_:)) {
      menuItem.target = self
    }
    item.menu = menu
    statusItem = item
    setStatus(busy: false, tooltip: "自動續簽")
  }

  /// Switches the menu bar icon between idle and busy, and updates its tooltip.
  func setStatus(busy: Bool, tooltip: String) {
    let symbol = busy ? "arrow.triangle.2.circlepath" : "checkmark.seal"
    let image = NSImage(systemSymbolName: symbol, accessibilityDescription: "自動續簽")
    image?.isTemplate = true
    statusItem?.button?.image = image
    statusItem?.button?.toolTip = tooltip
  }

  @objc private func openWindow() {
    showMainWindow()
  }

  @objc private func resignNow() {
    systemChannel?.send(event: "resignNow")
  }

  func showMainWindow() {
    guard let window = mainFlutterWindow else { return }
    NSApp.activate(ignoringOtherApps: true)
    window.makeKeyAndOrderFront(nil)
  }
}
