import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow, NSWindowDelegate {
  private var trayChannel: FlutterMethodChannel?

  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)
    self.delegate = self

    RegisterGeneratedPlugins(registry: flutterViewController)

    let channel = FlutterMethodChannel(
      name: "com.oeditus.mammoth/desktop_tray",
      binaryMessenger: flutterViewController.engine.binaryMessenger
    )
    channel.setMethodCallHandler { call, result in
      let appDelegate = NSApp.delegate as? AppDelegate
      switch call.method {
      case "quit":
        result(nil)
        appDelegate?.quitMammoth()
      case "showWindow":
        appDelegate?.showMainWindow()
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
    trayChannel = channel

    super.awakeFromNib()
  }

  func windowShouldClose(_ sender: NSWindow) -> Bool {
    if let appDelegate = NSApp.delegate as? AppDelegate, !appDelegate.allowQuit {
      sender.orderOut(nil)
      return false
    }
    return true
  }
}
