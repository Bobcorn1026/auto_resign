import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  private var usbWatcher: UsbDeviceWatcher?

  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)
    self.title = "自動續簽"
    // Keep the window (and Flutter view) alive when the user closes it.
    self.isReleasedWhenClosed = false

    RegisterGeneratedPlugins(registry: flutterViewController)

    let messenger = flutterViewController.engine.binaryMessenger
    let watcher = UsbDeviceWatcher()
    FlutterEventChannel(name: "auto_resign/usb", binaryMessenger: messenger)
      .setStreamHandler(watcher)
    usbWatcher = watcher

    let delegate = NSApp.delegate as? AppDelegate
    delegate?.systemChannel = SystemChannel(messenger: messenger, appDelegate: delegate)

    super.awakeFromNib()
  }
}
