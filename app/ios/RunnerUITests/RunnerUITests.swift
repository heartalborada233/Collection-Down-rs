import XCTest

/// Exercise the real UIKit controls and Flutter model, without downloading
/// files or depending on a public API. Run this suite on both phone and iPad.
@MainActor
final class RunnerUITests: XCTestCase {
  private let app = XCUIApplication()

  private func launch() {
    continueAfterFailure = false
    XCUIDevice.shared.orientation = .portrait
    app.launchArguments = ["-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
    app.launchEnvironment["COLLECTION_DOWN_NO_AUTO_CHECK"] = "1"
    app.launch()
    XCTAssertTrue(app.segmentedControls.firstMatch.waitForExistence(timeout: 20))
  }

  private func button(_ title: String) -> XCUIElement {
    app.buttons[title].firstMatch
  }

  private func tap(_ element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
    XCTAssertTrue(element.waitForExistence(timeout: 5), file: file, line: line)
    XCTAssertTrue(element.isHittable, file: file, line: line)
    element.tap()
  }

  private func labeled(_ text: String) -> XCUIElement {
    app.descendants(matching: .any).matching(
      NSPredicate(format: "label CONTAINS %@", text)
    ).firstMatch
  }

  private func capture(_ name: String) {
    let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
    attachment.name = name
    attachment.lifetime = .keepAlways
    add(attachment)
  }

  func testNavigationAndRotation() {
    launch()
    let isPad = app.windows.firstMatch.frame.width >= 700
    let field = app.textFields.firstMatch
    XCTAssertTrue(button("ios.tabs.search").isSelected)
    XCTAssertGreaterThanOrEqual(button("识别二维码").frame.height, 44)
    XCTAssertGreaterThanOrEqual(field.frame.height, 44)
    capture("01-search")
    if isPad {
      let originalWidth = field.frame.width
      tap(button("隐藏侧栏"))
      XCTAssertTrue(button("显示侧栏").waitForExistence(timeout: 5))
      XCTAssertGreaterThan(field.frame.width, originalWidth)
      capture("02-expanded")
      tap(button("显示侧栏"))
    } else {
      XCTAssertTrue(app.tabBars.firstMatch.exists)
    }
    tap(button("ios.tabs.downloads"))
    XCTAssertTrue(labeled("下载管理").waitForExistence(timeout: 4))
    XCTAssertTrue(button("ios.tabs.downloads").isSelected)
    capture("03-downloads")
    if button("浏览资源").exists {
      tap(button("浏览资源"))
    } else {
      tap(button("ios.tabs.search"))
    }
    XCTAssertTrue(field.waitForExistence(timeout: 5))
    XCTAssertTrue(button("ios.tabs.search").isSelected)
    XCUIDevice.shared.orientation = .landscapeLeft
    defer { XCUIDevice.shared.orientation = .portrait }
    let landscape = NSPredicate { _, _ in
      let frame = self.app.windows.firstMatch.frame
      return frame.width > frame.height && self.app.segmentedControls.firstMatch.frame.width > 250
        && self.app.segmentedControls.firstMatch.frame.height < 80
    }
    let rotated = XCTNSPredicateExpectation(predicate: landscape, object: nil)
    XCTAssertEqual(XCTWaiter.wait(for: [rotated], timeout: 6), .completed)
    XCTAssertEqual(button("隐藏侧栏").exists, isPad)
    XCTAssertTrue(field.isHittable)
    capture("04-landscape")
  }

  func testScopeSelectionAndInvalidID() {
    launch()
    let segments = app.segmentedControls.firstMatch.buttons
    tap(segments["收藏集 ID"])
    XCTAssertTrue(segments["收藏集 ID"].isSelected)
    let field = app.textFields.firstMatch
    XCTAssertTrue(field.waitForExistence(timeout: 4))
    field.tap()
    field.typeText("0")
    tap(button("ios.search.submit"))
    XCTAssertTrue(labeled("请输入有效的数字 ID").waitForExistence(timeout: 4))
    // An iPad number pad may float without changing the bottom inset.
    // Dismissal must be available as long as the field is focused.
    XCTAssertTrue(button("收起键盘").waitForExistence(timeout: 4))
    capture("05-invalid-id")
    tap(button("收起键盘"))
    XCTAssertTrue(button("识别二维码").waitForExistence(timeout: 4))
    XCTAssertEqual(field.value as? String, "0")
    tap(segments["装扮 ID"])
    XCTAssertTrue(segments["装扮 ID"].isSelected)
    XCTAssertFalse(labeled("请输入有效的数字 ID").exists)
    tap(segments["关键词"])
    XCTAssertTrue(segments["关键词"].isSelected)
    XCTAssertTrue(button("ios.tabs.search").waitForExistence(timeout: 4))
  }

  private func openSettings() {
    launch()
    let settings = button("ios.tabs.settings")
    tap(settings)
    // A cold simulator can expose UIKit tabs before Flutter has mounted the page.
    let systemTheme = app.segmentedControls.firstMatch.buttons["系统"]
    if !systemTheme.waitForExistence(timeout: 2) { tap(settings) }
    XCTAssertTrue(systemTheme.waitForExistence(timeout: 4))
  }

  func testGitHubUpdateSettings() {
    openSettings()
    let github = labeled("GitHub 主页")
    for _ in 0..<4 {
      if github.exists && github.isHittable { break }
      app.swipeUp()
    }
    XCTAssertTrue(github.waitForExistence(timeout: 6))
    XCTAssertTrue(github.isHittable)
    XCTAssertTrue(labeled("检查更新").exists)
    XCTAssertTrue(labeled("问题反馈").exists)
    XCTAssertTrue(labeled("版本发布").exists)
    XCTAssertTrue(labeled("启动时自动检查更新").exists)
    let preview = labeled("接收预发布版")
    let original = labeled("仅正式版").exists
    tap(preview)
    XCTAssertTrue(labeled(original ? "正式版和预发布版" : "仅正式版").waitForExistence(timeout: 4))
    tap(preview)
    XCTAssertTrue(labeled(original ? "仅正式版" : "正式版和预发布版").waitForExistence(timeout: 4))
    capture("github-update-settings")
  }

  func testSettingsAndAppearance() {
    openSettings()
    let themes = app.segmentedControls.firstMatch.buttons
    func selectTheme(_ name: String) {
      let segment = themes[name]
      XCTAssertTrue(segment.waitForExistence(timeout: 4))
      XCTAssertTrue(segment.isEnabled)
      if segment.isHittable {
        segment.tap()
      } else {
        // In a scrollable Flutter list XCTest can report a visible UIKit
        // segment as non-hittable. Tap its actual frame and verify selection.
        let frame = segment.frame
        XCTAssertFalse(frame.isEmpty)
        XCTAssertTrue(app.frame.contains(frame))
        app.coordinate(withNormalizedOffset: .zero)
          .withOffset(CGVector(dx: frame.midX - app.frame.minX, dy: frame.midY - app.frame.minY)).tap()
      }
      XCTAssertTrue(segment.isSelected)
    }
    let original = ["系统", "浅色", "深色"].first { themes[$0].isSelected }
    defer {
      if let original, !themes[original].isSelected { selectTheme(original) }
    }
    capture("06-settings")
    selectTheme("深色")
    let overwrite = app.switches["覆盖已有文件"]
    let before = overwrite.value as? String
    tap(overwrite)
    XCTAssertNotEqual(overwrite.value as? String, before)
    tap(overwrite)
    XCTAssertEqual(overwrite.value as? String, before)
    capture("07-settings-dark")
    selectTheme("浅色")
    XCTAssertTrue(button("ios.tabs.settings").isSelected)
  }

  #if targetEnvironment(simulator)
    func testLocalIndexFiltering() throws {
      let csv = FileManager.default.temporaryDirectory.appendingPathComponent(
        UUID().uuidString + ".csv")
      let rows = (1...100).map { "\(7100 + $0),春日列车 · 第 \($0) 辑,true" }
      try (["act_id,act_title,status"] + rows).joined(separator: "\n")
        .write(to: csv, atomically: true, encoding: .utf8)
      defer { try? FileManager.default.removeItem(at: csv) }
      app.launchEnvironment["COLLECTION_DOWN_CSV"] = csv.path
      launch()
      tap(app.segmentedControls.firstMatch.buttons["CSV"])
      XCTAssertTrue(labeled("春日列车 · 第 1 辑").waitForExistence(timeout: 5))
      capture("08-index")
      let field = app.textFields.firstMatch
      tap(field)
      field.typeText("7199")
      XCTAssertTrue(labeled("春日列车 · 第 99 辑").waitForExistence(timeout: 4))
      XCTAssertFalse(labeled("春日列车 · 第 1 辑").exists)
      if button("收起键盘").exists { tap(button("收起键盘")) }
      capture("09-filtered")
    }
  #endif
}
