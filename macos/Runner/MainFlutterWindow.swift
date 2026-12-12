import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  private var vault: AppleBridge?

  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    contentMinSize = NSSize(width: 360, height: 440)
    setFrame(windowFrame, display: true)
    setFrameAutosaveName("Open Authenticator")

    RegisterGeneratedPlugins(registry: flutterViewController)
    vault = AppleBridge(messenger: flutterViewController.engine.binaryMessenger)

    super.awakeFromNib()
  }
}
