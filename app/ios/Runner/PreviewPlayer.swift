import AVFoundation
import AVKit
import Flutter
import UIKit

/// Use AVKit for the formats supported by the system. Flutter owns the route
/// and can fall back to media_kit for unsupported streams or HTTP mirrors.
final class PreviewPlayerFactory: NSObject, FlutterPlatformViewFactory {
  static let viewType = "collection/ios-video"
  private let registrar: FlutterPluginRegistrar

  init(registrar: FlutterPluginRegistrar) {
    self.registrar = registrar
  }

  func create(
    withFrame frame: CGRect, viewIdentifier viewId: Int64, arguments args: Any?
  ) -> FlutterPlatformView {
    PreviewPlayer(
      frame: frame,
      parent: registrar.viewController,
      channel: FlutterMethodChannel(
        name: "\(Self.viewType)/\(viewId)", binaryMessenger: registrar.messenger()))
  }
}

private final class PreviewPlayer: NSObject, FlutterPlatformView {
  private let container: UIView
  private let controller = AVPlayerViewController()
  private let channel: FlutterMethodChannel
  private var status: NSKeyValueObservation?
  private var display: NSKeyValueObservation?
  private var failure: NSObjectProtocol?
  private var failed = false

  init(frame: CGRect, parent: UIViewController?, channel: FlutterMethodChannel) {
    self.channel = channel
    container = UIView(frame: frame)
    super.init()
    controller.allowsPictureInPicturePlayback = false
    controller.videoGravity = .resizeAspect
    parent?.addChild(controller)
    controller.view.frame = container.bounds
    controller.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    container.addSubview(controller.view)
    if let parent { controller.didMove(toParent: parent) }
    channel.setMethodCallHandler { [weak self] call, reply in
      guard call.method == "play", let options = call.arguments as? [String: String],
        let location = options["location"]
      else {
        reply(FlutterMethodNotImplemented)
        return
      }
      self?.play(location, agent: options["agent"] ?? "")
      reply(nil)
    }
  }

  func view() -> UIView { container }

  private func play(_ location: String, agent: String) {
    let url: URL
    if location.hasPrefix("/") {
      url = URL(fileURLWithPath: location)
    } else if let source = URL(string: location), ["file", "https", "http"].contains(source.scheme)
    {
      url = source
    } else {
      fallback()
      return
    }
    var options: [String: Any] = [:]
    if #available(iOS 16.0, *), !url.isFileURL, !agent.isEmpty {
      options[AVURLAssetHTTPUserAgentKey] = agent
    }
    try? AVAudioSession.sharedInstance().setCategory(
      .playback, mode: .moviePlayback, options: .mixWithOthers)
    let item = AVPlayerItem(asset: AVURLAsset(url: url, options: options))
    let player = AVPlayer(playerItem: item)
    controller.player = player
    status = item.observe(\.status, options: [.initial, .new]) { [weak self] item, _ in
      if item.status == .failed {
        DispatchQueue.main.async { self?.fallback() }
      }
    }
    display = controller.observe(\.isReadyForDisplay, options: [.initial, .new]) {
      [weak self] controller, _ in
      if controller.isReadyForDisplay {
        DispatchQueue.main.async { self?.channel.invokeMethod("ready", arguments: nil) }
      }
    }
    failure = NotificationCenter.default.addObserver(
      forName: AVPlayerItem.failedToPlayToEndTimeNotification, object: item, queue: .main
    ) { [weak self] _ in self?.fallback() }
    player.play()
  }

  private func fallback() {
    guard !failed else { return }
    failed = true
    controller.player?.pause()
    channel.invokeMethod("failed", arguments: nil)
  }

  deinit {
    channel.setMethodCallHandler(nil)
    status?.invalidate()
    display?.invalidate()
    if let failure { NotificationCenter.default.removeObserver(failure) }
    controller.player?.pause()
    controller.player = nil
    controller.willMove(toParent: nil)
    controller.view.removeFromSuperview()
    controller.removeFromParent()
  }
}
