import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow, NSDraggingDestination {
  private var channel: FlutterMethodChannel?
  private let workspace = MacWorkspace()

  @IBAction func showSettings(_ sender: Any?) { workspace.showSettings() }
  @IBAction func showDownloads(_ sender: Any?) { workspace.showDownloads() }
  @IBAction func focusSearch(_ sender: Any?) { workspace.focusSearch() }
  @IBAction func showPrevious(_ sender: Any?) { workspace.back() }
  @IBAction func refreshPage(_ sender: Any?) { workspace.refresh() }
  @IBAction func toggleNavigation(_ sender: Any?) { workspace.toggleSidebar(sender) }

  func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
    return sender.draggingPasteboard.canReadObject(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) ? .copy : []
  }

  func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
    guard let url = sender.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true])?.first as? URL else { return false }
    channel?.invokeMethod("dropImage", arguments: url.path)
    return true
  }

  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    self.isReleasedWhenClosed = false
    let windowFrame = self.frame
    workspace.install(in: self, flutter: flutterViewController)
    self.setFrame(windowFrame, display: true)
    if !setFrameUsingName("CollectionDownMain") { center() }
    setFrameAutosaveName("CollectionDownMain")

    registerForDraggedTypes([.fileURL])
    channel = FlutterMethodChannel(name: "collection/platform", binaryMessenger: flutterViewController.engine.binaryMessenger)
    channel?.setMethodCallHandler { call, result in
      guard call.method == "clipboardImage" else { result(FlutterMethodNotImplemented); return }
      guard let data = NSImage(pasteboard: .general)?.tiffRepresentation,
            let png = NSBitmapImageRep(data: data)?.representation(using: .png, properties: [:]) else { result(nil); return }
      result(FlutterStandardTypedData(bytes: png))
    }
    let registrar = flutterViewController.registrar(forPlugin: "CollectionButtons")
    registrar.register(MacButtonFactory(messenger: registrar.messenger), withId: "collection/button")
    RegisterGeneratedPlugins(registry: flutterViewController)

    super.awakeFromNib()
  }
}
