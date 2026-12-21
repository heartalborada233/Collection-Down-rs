import Flutter
import UIKit

/// Only navigation and floating controls use platform views. Keeping them in
/// Flutter's view tree lets dialogs, accessibility and hit testing stay in order.
final class CollectionChromeFactory: NSObject, FlutterPlatformViewFactory {
  static let viewType = "collection/ios-chrome"
  private let messenger: FlutterBinaryMessenger

  init(messenger: FlutterBinaryMessenger) {
    self.messenger = messenger
  }

  func createArgsCodec() -> FlutterMessageCodec & NSObjectProtocol {
    FlutterStandardMessageCodec.sharedInstance()
  }

  func create(
    withFrame frame: CGRect, viewIdentifier viewId: Int64, arguments args: Any?
  ) -> FlutterPlatformView {
    let channel = FlutterMethodChannel(
      name: "\(Self.viewType)/\(viewId)", binaryMessenger: messenger)
    return CollectionChrome(frame: frame, channel: channel, options: args as? [String: Any] ?? [:])
  }
}

private final class CollectionChrome: NSObject, FlutterPlatformView, UITabBarDelegate {
  private let content: UIView
  private var toggle: UISwitch?
  private let channel: FlutterMethodChannel

  init(frame: CGRect, channel: FlutterMethodChannel, options: [String: Any]) {
    self.channel = channel
    switch options["kind"] as? String {
    case "tabs":
      let bar = UITabBar(frame: frame)
      let items = [
        ("搜索", "magnifyingglass", "search"),
        ("下载", "arrow.down.circle", "downloads"),
        ("设置", "gearshape", "settings"),
      ]
      bar.items = items.enumerated().map { index, spec in
        let item = UITabBarItem(title: spec.0, image: UIImage(systemName: spec.1), tag: index)
        item.accessibilityIdentifier = "ios.tabs." + spec.2
        return item
      }
      content = bar
    case "segments":
      let segments = UISegmentedControl(items: options["labels"] as? [String] ?? [])
      segments.frame = frame
      segments.addAction(
        UIAction { [weak segments] _ in
          guard let index = segments?.selectedSegmentIndex else { return }
          channel.invokeMethod("activate", arguments: index)
        }, for: .valueChanged)
      content = segments
    case "toggle":
      let toggle = UISwitch()
      toggle.accessibilityLabel = options["label"] as? String
      toggle.addAction(
        UIAction { [weak toggle] _ in
          channel.invokeMethod("activate", arguments: toggle?.isOn == true ? 1 : 0)
        }, for: .valueChanged)
      self.toggle = toggle
      let holder = UIStackView(arrangedSubviews: [toggle])
      holder.alignment = .center
      holder.frame = frame
      content = holder
    case "button":
      var config: UIButton.Configuration
      if #available(iOS 26.0, *) {
        config = .glass()
      } else {
        config = .gray()
      }
      config.cornerStyle = .capsule
      config.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(
        pointSize: 20, weight: .medium)
      config.baseForegroundColor = .label
      config.image = UIImage(systemName: options["symbol"] as? String ?? "")
      config.contentInsets = .zero
      let button = UIButton(configuration: config)
      button.frame = frame
      button.addAction(
        UIAction { _ in channel.invokeMethod("activate", arguments: nil) }, for: .touchUpInside)
      content = button
    default:
      let effect: UIVisualEffect
      if #available(iOS 26.0, *) {
        effect = UIGlassEffect(style: .regular)
      } else {
        effect = UIBlurEffect(style: .systemMaterial)
      }
      let material = UIVisualEffectView(effect: effect)
      material.frame = frame
      material.layer.cornerCurve = .continuous
      material.layer.cornerRadius = options["radius"] as? CGFloat ?? 0
      material.clipsToBounds = true
      material.isUserInteractionEnabled = false
      content = material
    }
    super.init()
    (content as? UITabBar)?.delegate = self
    update(options)
    channel.setMethodCallHandler { [weak self] call, reply in
      guard call.method == "update", let values = call.arguments as? [String: Any] else {
        reply(FlutterMethodNotImplemented)
        return
      }
      self?.update(values)
      reply(nil)
    }
  }

  deinit { channel.setMethodCallHandler(nil) }

  func view() -> UIView { content }

  private func update(_ options: [String: Any]) {
    content.overrideUserInterfaceStyle = options["dark"] as? Bool == true ? .dark : .light
    if let button = content as? UIButton {
      button.accessibilityLabel = options["label"] as? String
    }
    guard let index = options["selection"] as? Int else { return }
    // Do not reassign an in-flight native selection when Flutter echoes it
    // back. UIKit animates the capsule and handles Reduce Motion itself.
    if let bar = content as? UITabBar, let items = bar.items, items.indices.contains(index) {
      if bar.selectedItem !== items[index] { bar.selectedItem = items[index] }
      let count = options["downloads"] as? Int ?? 0
      items[1].badgeValue = count > 0 ? (count > 99 ? "99+" : String(count)) : nil
    } else if let segments = content as? UISegmentedControl,
      (0..<segments.numberOfSegments).contains(index),
      segments.selectedSegmentIndex != index
    {
      segments.selectedSegmentIndex = index
    } else if let toggle, toggle.isOn != (index == 1) {
      toggle.setOn(
        index == 1, animated: toggle.window != nil && !UIAccessibility.isReduceMotionEnabled)
    }
  }

  func tabBar(_ tabBar: UITabBar, didSelect item: UITabBarItem) {
    channel.invokeMethod("activate", arguments: item.tag)
  }
}
