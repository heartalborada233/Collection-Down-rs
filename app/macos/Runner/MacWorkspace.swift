import Cocoa
import FlutterMacOS
import SwiftUI

/// AppKit owns the window chrome. Flutter remains the source of truth for
/// navigation, the current query and the download queue.
private enum Destination: Hashable {
  case search(Int), downloads, settings
}

private final class SidebarState: ObservableObject {
  @Published var selection = Destination.search(0)
  @Published var downloads = 0
  @Published var enabled = false
}

private struct Sidebar: View {
  @ObservedObject var state: SidebarState
  let select: (Destination) -> Void

  var body: some View {
    List(selection: Binding<Destination?>(
      get: { state.selection },
      set: { if let index = $0 { select(index) } }
    )) {
      Section("资源") {
        Label("关键词搜索", systemImage: "magnifyingglass").tag(Destination.search(0))
        Label("收藏集 ID", systemImage: "rectangle.stack").tag(Destination.search(1))
        Label("装扮 ID", systemImage: "paintpalette").tag(Destination.search(2))
        Label("CSV 查询", systemImage: "tablecells").tag(Destination.search(3))
      }
      Section("管理") {
        Label("下载", systemImage: "arrow.down.circle").badge(state.downloads).tag(Destination.downloads)
        Label("设置", systemImage: "gearshape").tag(Destination.settings)
      }
    }
    .listStyle(.sidebar)
    .disabled(!state.enabled)
  }
}

private extension NSToolbarItem.Identifier {
  static let back = Self("collection.back")
  static let qr = Self("collection.qr")
  static let reload = Self("collection.reload")
  static let search = Self("collection.search")
  static let folder = Self("collection.folder")
}

final class MacWorkspace: NSSplitViewController, NSToolbarDelegate, NSSearchFieldDelegate {
  private let sidebar = SidebarState()
  private let bar = NSToolbar(identifier: "collection.workspace")
  private let search = NSSearchToolbarItem(itemIdentifier: .search)
  private let reload = NSToolbarItem(itemIdentifier: .reload)
  private var channel: FlutterMethodChannel!
  private var wantsSearch = false
  private var showingDetail = false
  private var searching = false

  func install(in window: NSWindow, flutter: FlutterViewController) {
    splitView.isVertical = true
    splitView.dividerStyle = .thin
    splitView.autosaveName = "CollectionDownSidebar"
    let navigation = NSHostingController(rootView: Sidebar(state: sidebar) { [weak self] item in
      switch item {
      case .search(let mode): self?.send("mode", mode)
      case .downloads: self?.showDownloads()
      case .settings: self?.showSettings()
      }
    })
    let source = NSSplitViewItem(sidebarWithViewController: navigation)
    source.minimumThickness = 176
    source.maximumThickness = 300
    source.preferredThicknessFraction = 0.21
    addSplitViewItem(source)

    // A Flutter view isn't an NSScrollView. Use the real safe area rather
    // than guessing the title bar height in Dart, including in full screen.
    let pane = NSViewController()
    pane.view = NSView()
    pane.addChild(flutter)
    let content = flutter.view
    content.translatesAutoresizingMaskIntoConstraints = false
    pane.view.addSubview(content)
    let guide = pane.view.safeAreaLayoutGuide
    NSLayoutConstraint.activate([
      content.topAnchor.constraint(equalTo: guide.topAnchor),
      content.bottomAnchor.constraint(equalTo: guide.bottomAnchor),
      content.leadingAnchor.constraint(equalTo: guide.leadingAnchor),
      content.trailingAnchor.constraint(equalTo: guide.trailingAnchor),
    ])
    let detail = NSSplitViewItem(viewController: pane)
    detail.minimumThickness = 420
    addSplitViewItem(detail)

    window.styleMask.insert(.fullSizeContentView)
    window.contentViewController = self
    window.toolbarStyle = .unified
    bar.displayMode = .iconOnly
    bar.sizeMode = .regular
    bar.delegate = self
    window.toolbar = bar
    window.contentMinSize = NSSize(width: 610, height: 420)

    search.preferredWidthForSearchField = 248
    search.searchField.delegate = self
    search.searchField.sendsWholeSearchString = true
    search.searchField.target = self
    search.searchField.action = #selector(submit)
    channel = FlutterMethodChannel(name: "collection/macos", binaryMessenger: flutter.engine.binaryMessenger)
    channel.setMethodCallHandler { [weak self, weak window] call, result in
      guard let self, let window else { result(FlutterMethodNotImplemented); return }
      switch call.method {
      case "sync":
        if let state = call.arguments as? [String: Any] { self.sync(state, window: window) }
      case "focusSearch": self.focusSearch()
      case "toggleSidebar": self.toggleSidebar(nil)
      default: result(FlutterMethodNotImplemented); return
      }
      result(nil)
    }
  }

  private func sync(_ state: [String: Any], window: NSWindow) {
    guard let tab = state["tab"] as? Int, let mode = state["mode"] as? Int else { return }
    let destination: Destination = tab == 0 ? .search(mode) : tab == 1 ? .downloads : .settings
    let changed = destination != sidebar.selection
    if changed { sidebar.selection = destination }
    sidebar.downloads = state["active"] as? Int ?? 0
    sidebar.enabled = state["enabled"] as? Bool ?? false
    showingDetail = tab == 0 && state["detail"] as? Bool == true
    window.title = state["title"] as? String ?? "Collection Down"
    switch state["theme"] as? String {
    case "dark": window.appearance = NSAppearance(named: .darkAqua)
    case "light": window.appearance = NSAppearance(named: .aqua)
    default: window.appearance = nil
    }

    searching = tab == 0 && !showingDetail
    if !searching && search.searchField.currentEditor() != nil {
      search.endSearchInteraction()
    }
    setVisible(.back, showingDetail, at: 2)
    setVisible(.qr, searching, at: 3)
    setVisible(.reload, tab == 0)
    setVisible(.search, searching)
    setVisible(.folder, tab == 1)
    let busy = state["busy"] as? Bool == true
    configure(reload, busy ? "停止" : "刷新", busy ? "xmark" : "arrow.clockwise", #selector(refresh))
    for item in bar.items where [.back, .qr, .reload, .search, .folder].contains(item.itemIdentifier) {
      item.isEnabled = sidebar.enabled
    }
    let field = search.searchField
    field.isEnabled = sidebar.enabled
    field.placeholderString = state["placeholder"] as? String
    let query = state["query"] as? String ?? ""
    if field.stringValue != query && (changed || field.currentEditor() == nil) {
      field.stringValue = query
    }
    if searching && wantsSearch {
      // The newly inserted item's field isn't in the responder chain yet.
      wantsSearch = false
      DispatchQueue.main.async { [weak self] in
        guard let self, self.searching else { return }
        self.focusSearch()
      }
    }
  }

  // Keep the actual search item mounted during edits so IME composition and
  // the field editor's undo stack survive asynchronous results.
  private func setVisible(_ id: NSToolbarItem.Identifier, _ visible: Bool, at index: Int? = nil) {
    if let existing = bar.items.firstIndex(where: { $0.itemIdentifier == id }) {
      if !visible { bar.removeItem(at: existing) }
    } else if visible {
      bar.insertItem(withItemIdentifier: id, at: min(index ?? bar.items.count, bar.items.count))
    }
  }

  private func configure(_ item: NSToolbarItem, _ label: String, _ symbol: String, _ action: Selector) {
    item.label = label
    item.toolTip = label
    item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: label)
    item.target = self
    item.action = action
    item.autovalidates = false
  }

  func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
    [.toggleSidebar, .sidebarTrackingSeparator, .flexibleSpace]
  }

  func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
    toolbarDefaultItemIdentifiers(toolbar) + [.back, .qr, .reload, .folder, .search]
  }

  func toolbar(_ toolbar: NSToolbar, itemForItemIdentifier id: NSToolbarItem.Identifier,
               willBeInsertedIntoToolbar flag: Bool) -> NSToolbarItem? {
    let item = NSToolbarItem(itemIdentifier: id)
    switch id {
    case .back:
      item.isNavigational = true
      configure(item, "返回", "chevron.left", #selector(back))
    case .qr: configure(item, "识别二维码…", "qrcode.viewfinder", #selector(chooseQR))
    case .folder: configure(item, "在访达中打开下载文件夹", "folder", #selector(openFolder))
    case .reload: return reload
    case .search: return search
    default: return nil
    }
    return item
  }

  private func send(_ method: String, _ arguments: Any? = nil) {
    guard sidebar.enabled else { return }
    channel.invokeMethod(method, arguments: arguments)
  }

  func controlTextDidChange(_ notification: Notification) {
    guard searching, let editor = search.searchField.currentEditor() as? NSTextView,
          !editor.hasMarkedText() else { return }
    send("edit", search.searchField.stringValue)
  }

  @objc private func submit() {
    if searching { send("submit", search.searchField.stringValue) }
  }
  @objc private func chooseQR() { send("qr") }
  @objc private func openFolder() { send("folder") }
  @objc func refresh() { if searching || showingDetail { send("reload") } }
  @objc func back() { if showingDetail { send("back") } }
  func showSettings() { send("tab", 2) }
  func showDownloads() { send("tab", 1) }

  func focusSearch() {
    guard sidebar.enabled else { return }
    wantsSearch = !searching
    if wantsSearch {
      send("focusSearch")
    } else {
      view.window?.layoutIfNeeded()
      search.beginSearchInteraction()
      search.searchField.selectText(nil)
    }
  }
}

/// Render empty-state actions with the same native button metrics, focus
/// ring and appearance as the rest of the window.
final class MacButtonFactory: NSObject, FlutterPlatformViewFactory {
  private let messenger: FlutterBinaryMessenger

  init(messenger: FlutterBinaryMessenger) {
    self.messenger = messenger
  }

  func createArgsCodec() -> (FlutterMessageCodec & NSObjectProtocol)? {
    FlutterStandardMessageCodec.sharedInstance()
  }

  func create(withViewIdentifier id: Int64, arguments: Any?) -> NSView {
    guard let args = arguments as? [String: String], let title = args["title"] else {
      return NSView()
    }
    let channel = FlutterMethodChannel(name: "collection/button/\(id)", binaryMessenger: messenger)
    let button = Button {
      channel.invokeMethod("press", arguments: nil)
    } label: {
      if let icon = args["symbol"] {
        Label(title, systemImage: icon).labelStyle(.titleAndIcon)
      } else {
        Text(title)
      }
    }
    .buttonStyle(.bordered)
    .controlSize(.large)
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    return NSHostingView(rootView: button)
  }
}
