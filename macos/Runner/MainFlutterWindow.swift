import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  private var visibilityChannel: FlutterMethodChannel?
  private var hideFallback: DispatchWorkItem?
  private var hidePending = false

  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)

    RegisterGeneratedPlugins(registry: flutterViewController)
    visibilityChannel = FlutterMethodChannel(
      name: "dev.giffer/window",
      binaryMessenger: flutterViewController.engine.binaryMessenger
    )

    super.awakeFromNib()
  }

  override func close() {
    guard !hidePending else { return }
    hidePending = true
    hideFallback?.cancel()
    let fallback = DispatchWorkItem { [weak self] in
      self?.finishHiding()
    }
    hideFallback = fallback
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: fallback)

    visibilityChannel?.invokeMethod("prepareToHide", arguments: nil) { [weak self] _ in
      self?.finishHiding()
    }
  }

  func showGiffer() {
    hidePending = false
    hideFallback?.cancel()
    hideFallback = nil
    makeKeyAndOrderFront(nil)
    visibilityChannel?.invokeMethod("restoreAfterShow", arguments: nil)
  }

  private func finishHiding() {
    guard hidePending else { return }
    hidePending = false
    hideFallback?.cancel()
    hideFallback = nil
    orderOut(nil)
  }
}
