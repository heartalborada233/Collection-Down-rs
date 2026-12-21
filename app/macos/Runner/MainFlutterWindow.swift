import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow, NSDraggingDestination {
  private var channel: FlutterMethodChannel?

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
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)
    self.styleMask.insert(.fullSizeContentView)
    self.titlebarAppearsTransparent = true
    self.titleVisibility = .hidden

    registerForDraggedTypes([.fileURL])
    channel = FlutterMethodChannel(name: "collection/platform", binaryMessenger: flutterViewController.engine.binaryMessenger)
    channel?.setMethodCallHandler { call, result in
      guard call.method == "clipboardImage" else { result(FlutterMethodNotImplemented); return }
      guard let data = NSImage(pasteboard: .general)?.tiffRepresentation,
            let png = NSBitmapImageRep(data: data)?.representation(using: .png, properties: [:]) else { result(nil); return }
      result(FlutterStandardTypedData(bytes: png))
    }
    RegisterGeneratedPlugins(registry: flutterViewController)

    super.awakeFromNib()
  }
}
