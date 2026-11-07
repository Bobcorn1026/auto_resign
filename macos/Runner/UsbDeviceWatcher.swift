import FlutterMacOS
import Foundation
import IOKit
import IOKit.usb

/// Streams iPhone/iPad USB attach and detach events to Dart.
///
/// Each event is a map: `{"event": "attached" | "detached", "name": String, "serial": String}`.
/// `serial` is the device UDID without dashes (e.g. `00008101000A1B2C3D4E5F60`).
final class UsbDeviceWatcher: NSObject, FlutterStreamHandler {
  private static let appleVendorId = 0x05AC
  private var sink: FlutterEventSink?
  private var notifyPort: IONotificationPortRef?
  private var addedIterator: io_iterator_t = 0
  private var removedIterator: io_iterator_t = 0

  func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink)
    -> FlutterError?
  {
    sink = events
    start()
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    stop()
    sink = nil
    return nil
  }

  private func matchingDictionary() -> CFDictionary {
    let matching = IOServiceMatching("IOUSBHostDevice") as NSMutableDictionary
    // idVendor alone is not a valid USB matching combination, so match it as a
    // plain registry property instead.
    matching[kIOPropertyMatchKey] = ["idVendor": UsbDeviceWatcher.appleVendorId]
    return matching
  }

  private func start() {
    guard notifyPort == nil, let port = IONotificationPortCreate(kIOMainPortDefault) else { return }
    notifyPort = port
    let source = IONotificationPortGetRunLoopSource(port).takeUnretainedValue()
    CFRunLoopAddSource(CFRunLoopGetMain(), source, .defaultMode)

    let context = Unmanaged.passUnretained(self).toOpaque()
    IOServiceAddMatchingNotification(
      port, kIOFirstMatchNotification, matchingDictionary(),
      { context, iterator in
        guard let context else { return }
        Unmanaged<UsbDeviceWatcher>.fromOpaque(context).takeUnretainedValue()
          .drain(iterator, event: "attached")
      }, context, &addedIterator)
    IOServiceAddMatchingNotification(
      port, kIOTerminatedNotification, matchingDictionary(),
      { context, iterator in
        guard let context else { return }
        Unmanaged<UsbDeviceWatcher>.fromOpaque(context).takeUnretainedValue()
          .drain(iterator, event: "detached")
      }, context, &removedIterator)

    // Devices already plugged in when the app starts are reported as attached too.
    drain(addedIterator, event: "attached")
    drain(removedIterator, event: nil)
  }

  private func stop() {
    if addedIterator != 0 { IOObjectRelease(addedIterator) }
    if removedIterator != 0 { IOObjectRelease(removedIterator) }
    addedIterator = 0
    removedIterator = 0
    if let port = notifyPort { IONotificationPortDestroy(port) }
    notifyPort = nil
  }

  /// Walks the iterator (which re-arms the notification) and emits matching devices.
  private func drain(_ iterator: io_iterator_t, event: String?) {
    while case let service = IOIteratorNext(iterator), service != 0 {
      defer { IOObjectRelease(service) }
      guard let event else { continue }
      let name = stringProperty(service, "USB Product Name") ?? ""
      guard name.contains("iPhone") || name.contains("iPad") || name.contains("iPod") else {
        continue
      }
      let serial = stringProperty(service, "USB Serial Number") ?? ""
      sink?(["event": event, "name": name, "serial": serial])
    }
  }

  private func stringProperty(_ service: io_object_t, _ key: String) -> String? {
    IORegistryEntryCreateCFProperty(service, key as CFString, kCFAllocatorDefault, 0)?
      .takeRetainedValue() as? String
  }
}
