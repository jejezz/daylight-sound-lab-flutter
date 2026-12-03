import Cocoa
import FlutterMacOS

@main
class AppDelegate: FlutterAppDelegate {
  override func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
    return true
  }

  override func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
    return true
  }

  // Single instance: macOS already runs one copy of the app. Files opened while
  // it runs (or at launch) arrive here and go to Dart as tabs; other URLs go on
  // to the plugins as before.
  override func application(_ application: NSApplication, open urls: [URL]) {
    let files = urls.filter { $0.isFileURL }
    let others = urls.filter { !$0.isFileURL }
    if !files.isEmpty {
      mainFlutterWindow?.makeKeyAndOrderFront(nil)
      NSApp.activate(ignoringOtherApps: true)
      InstanceChannel.shared.open(files.map { $0.path })
    }
    if !others.isEmpty { super.application(application, open: others) }
  }
}

/// Hands paths to Dart (lib/window/open_requests.dart). Paths that arrive before
/// Dart calls "ready" are held and returned as its answer.
final class InstanceChannel {
  static let shared = InstanceChannel()

  private var channel: FlutterMethodChannel?
  private var pending: [String] = []
  private var ready = false

  func attach(to controller: FlutterViewController) {
    let channel = FlutterMethodChannel(
      name: "daylight_sound_lab/instance", binaryMessenger: controller.engine.binaryMessenger)
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self = self, call.method == "ready" else {
        result(FlutterMethodNotImplemented)
        return
      }
      self.ready = true
      result(self.pending)
      self.pending = []
    }
    self.channel = channel
  }

  func open(_ paths: [String]) {
    guard !paths.isEmpty else { return }
    if ready, let channel = channel {
      channel.invokeMethod("open", arguments: paths)
    } else {
      pending.append(contentsOf: paths)
    }
  }
}
