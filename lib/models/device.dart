/// A physical iPhone/iPad known to CoreDevice (`xcrun devicectl`).
class Device {
  const Device({
    required this.udid,
    required this.name,
    required this.model,
    required this.connected,
    required this.transport,
    required this.developerModeEnabled,
  });

  final String udid;
  final String name;
  final String model;
  final bool connected;

  /// `wired`, `localNetwork`, ... (empty when not connected).
  final String transport;
  final bool developerModeEnabled;

  /// UDID as the USB serial number reports it (no dashes).
  String get usbSerial => udid.replaceAll('-', '');

  /// Parses `devicectl list devices --json-output` (uses the non-deprecated
  /// `properties` dictionary). Simulators are skipped.
  static List<Device> listFromDevicectlJson(Map<String, dynamic> json) {
    final devices = (json['result']?['devices'] as List?) ?? const [];
    final out = <Device>[];
    for (final raw in devices.cast<Map<String, dynamic>>()) {
      final props = (raw['properties'] as Map?)?.cast<String, dynamic>() ?? {};
      final hardware = (props['hardware'] as Map?) ?? const {};
      final connection = (props['connection'] as Map?) ?? const {};
      final state = (props['state'] as Map?) ?? const {};
      if (hardware['reality'] != 'physical') continue;
      final udid = hardware['udid'] as String?;
      if (udid == null) continue;
      final devMode = state['developerModeStatus'];
      out.add(
        Device(
          udid: udid,
          name: (state['name'] as String?) ?? udid,
          model:
              (hardware['marketingName'] as String?) ??
              (hardware['deviceType'] as String?) ??
              '',
          // `disconnected` + a transport = reachable, tunnel not opened yet
          // (any devicectl command on it opens one); unplugged = `unavailable`.
          connected:
              connection['state'] == 'connected' ||
              (connection['transportType'] != null &&
                  connection['state'] != 'unavailable'),
          transport: (connection['transportType'] as String?) ?? '',
          developerModeEnabled:
              devMode is Map && devMode.containsKey('enabled'),
        ),
      );
    }
    return out;
  }
}
