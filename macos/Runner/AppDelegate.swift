import Cocoa
import FlutterMacOS

@main
class AppDelegate: FlutterAppDelegate {
  private var statusItem: NSStatusItem?

  override func applicationDidFinishLaunching(_ notification: Notification) {
    super.applicationDidFinishLaunching(notification)
    installStatusItem()
  }

  override func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
    return false
  }

  override func applicationShouldHandleReopen(
    _ sender: NSApplication,
    hasVisibleWindows flag: Bool
  ) -> Bool {
    if !flag {
      showGiffer()
    }
    return true
  }

  override func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
    return true
  }

  private func installStatusItem() {
    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    if let button = item.button {
      button.image = makeStatusIcon()
      button.imagePosition = .imageOnly
      button.toolTip = "Giffer"
      button.setAccessibilityLabel("Giffer")
    }

    let menu = NSMenu()
    let openItem = NSMenuItem(
      title: "Open Giffer",
      action: #selector(showGiffer),
      keyEquivalent: ""
    )
    openItem.target = self
    menu.addItem(openItem)
    menu.addItem(.separator())

    let quitItem = NSMenuItem(
      title: "Quit Giffer",
      action: #selector(quitGiffer),
      keyEquivalent: "q"
    )
    quitItem.target = self
    menu.addItem(quitItem)

    item.menu = menu
    statusItem = item
  }

  private func makeStatusIcon() -> NSImage {
    if #available(macOS 11.0, *),
      let symbol = NSImage(
        systemSymbolName: "face.smiling",
        accessibilityDescription: "Giffer"
      )
    {
      let configuration = NSImage.SymbolConfiguration(pointSize: 15, weight: .semibold)
      let image = symbol.withSymbolConfiguration(configuration) ?? symbol
      image.isTemplate = true
      return image
    }

    let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { rect in
      let attributes: [NSAttributedString.Key: Any] = [
        .font: NSFont.boldSystemFont(ofSize: 14),
        .foregroundColor: NSColor.black,
      ]
      let text = NSString(string: "G")
      let size = text.size(withAttributes: attributes)
      text.draw(
        at: NSPoint(
          x: rect.midX - size.width / 2,
          y: rect.midY - size.height / 2
        ),
        withAttributes: attributes
      )
      return true
    }
    image.isTemplate = true
    image.accessibilityDescription = "Giffer"
    return image
  }

  @objc private func showGiffer() {
    if let window = mainFlutterWindow as? MainFlutterWindow {
      window.showGiffer()
    } else {
      mainFlutterWindow?.makeKeyAndOrderFront(nil)
    }
    NSApp.activate(ignoringOtherApps: true)
  }

  @objc private func quitGiffer() {
    NSApp.terminate(nil)
  }
}
