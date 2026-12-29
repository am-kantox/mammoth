import Cocoa
import FlutterMacOS

@main
class AppDelegate: FlutterAppDelegate {
  var allowQuit = false
  private var statusItem: NSStatusItem?

  override func applicationDidFinishLaunching(_ notification: Notification) {
    setupStatusItem()
    super.applicationDidFinishLaunching(notification)
  }

  override func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
    return false
  }

  override func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
    allowQuit = true
    return .terminateNow
  }

  override func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
    if !flag {
      showMainWindow()
    }
    return true
  }

  override func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
    return true
  }

  private func setupStatusItem() {
    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    if let button = item.button {
      if let icon = NSApp.applicationIconImage?.copy() as? NSImage {
        icon.size = NSSize(width: 18, height: 18)
        button.image = icon
      } else {
        button.title = "M"
      }
      button.toolTip = "Mammoth"
    }

    let menu = NSMenu()
    let showItem = NSMenuItem(
      title: "Show Mammoth",
      action: #selector(showMainWindow),
      keyEquivalent: ""
    )
    showItem.target = self
    menu.addItem(showItem)
    menu.addItem(NSMenuItem.separator())

    let quitItem = NSMenuItem(
      title: "Quit Mammoth",
      action: #selector(quitMammoth),
      keyEquivalent: "q"
    )
    quitItem.target = self
    menu.addItem(quitItem)

    item.menu = menu
    statusItem = item
  }

  @objc func showMainWindow() {
    NSApp.activate(ignoringOtherApps: true)
    mainFlutterWindow?.makeKeyAndOrderFront(nil)
  }

  @objc func quitMammoth() {
    allowQuit = true
    NSApp.terminate(nil)
  }
}
