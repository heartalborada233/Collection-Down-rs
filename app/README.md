# Collection Down 图形界面

Flutter 负责视图和交互，Rust 负责收藏集与装扮查询、下载、持久化和媒体处理。Windows 和 Android 使用独立的导航、控件和系统集成。macOS 使用原生 AppKit 窗口；iOS 和 iPadOS 使用 UIKit 导航和自适应 Flutter 页面；Linux 使用 Breeze 风格。

## Windows 启动其他平台界面

退出已运行的实例，在新版 Windows 程序目录执行 `.\collection_down.exe --ui=macos`。支持 windows、macos、ios、ipados、linux、android。开发时在 app 目录运行 `flutter run -d windows --dart-define=UI_PLATFORM=macos`。命令行参数优先，默认构建不传参数使用 Fluent 界面。

界面直接使用当前窗口。ios 和 ipados 共用自适应布局，宽度不足 700 时单栏，达到 700 时显示侧栏，达到 1100 时详情可显示三栏。系统窗口、目录选择和下载引擎使用 Windows 本机环境，任务和设置真实生效。

## GitHub Actions

在 Actions 中选择 CI → Run workflow，指定 all 或单个平台。也可以单独启动 Build 工作流。master 推送及拉取请求会执行测试和受影响平台的打包。构建产物在各次运行的 Artifacts 中保留 14 天。推送 v 开头的标签会在测试与全部构建成功后创建 Release 草稿和 SHA256SUMS。

- macOS 使用 scripts/build-macos.sh 合并两种架构的 Rust 静态库，输出未公证的应用 ZIP。关闭窗口后从 Dock 重开，退出应用结束进程。
- iOS 使用 scripts/build-ios.sh 构建模拟器应用与未签名真机应用。真机安装需在 Xcode 配置签名。下载存入应用文稿目录，后台挂起，前台恢复。下载页可分享或导出已完成文件。
- Linux 使用 scripts/build-linux.sh 分别构建 x64 和 ARM64 的 AppImage 和 tar.gz，桌面统一使用 Breeze 风格。运行环境需安装 GTK 3、libmpv 和 xdg-utils。
- Apple 和 Linux 脚本从仓库根目录运行，先在 app 目录执行 flutter pub get --enforce-lockfile。Apple 构建需要 macOS 和 Xcode，播放器库的 SwiftPM 包必须和视频插件配套，避免只链接空实现。Linux 脚本面向 Ubuntu CI，会通过 sudo 安装构建依赖。
- 发布前手工检查 Apple 真机前后台恢复与文件导出、macOS 双架构启动、Linux Wayland 和 X11 下的播放及目录选择。

## 版本号与更新验收

- 图形版以 `app/pubspec.yaml` 为准，终端版使用 `crates/tui/Cargo.toml` 的包版本。发布前同步修改两处，递增图形版构建号，并更新 Cargo.lock。示例：图形版 `0.2.0-rc.1+7`、终端版 `0.2.0-rc.1`、Git 标签 `v0.2.0-rc.1`。发布和比较保留预发布后缀，不使用应用桥接库版本或系统数字版本。
- 各图形版打包脚本共用 `scripts/stage-release.py --gui-version`。请让 Windows 上的 `python` 和其他平台的 `python3` 指向 Python 3。发布汇总和下列校验使用 Python 3.11+。标签触发的工作流先检查版本一致，再运行测试及各端打包。预发布草稿会标为 Pre-release，仍需维护者确认发布。
- 从仓库根目录执行 `python3 scripts/stage-release.py --check-tag v0.1.0`（替换为实际标签）、`python3 scripts/test-release.py -v` 和 `cargo test --workspace --locked update`。在 app 目录执行 `flutter test test/updates_test.dart`。这些测试不推送标签或发布附件。附件名变更时同步更新 `crates/core/src/updates/releases.rs` 中的目标表。
- 图形版首帧后、终端版交互会话启动时检查更新。桌面共享配置目录下的 `updates/state.json`，移动端使用应用私有目录。配置损坏时自动联网会暂停。关闭客户端，先备份并移走该文件即可重置更新偏好和缓存，不影响下载任务。原生 iOS 界面测试通过 `COLLECTION_DOWN_NO_AUTO_CHECK=1` 禁用启动联网。
- 发布后用旧版分别核对图形版、终端版的版本号、日志与实际下载链接。Windows 的 `--ui=macos` 等仅预览界面，不改变附件选择。iOS 真机未签名包与模拟器包不可混用。

## 从源码构建

### macOS

在装有 Xcode 26 或更高版本、CocoaPods、Flutter 和 Rust 的 Mac 上，从仓库根目录运行：

```bash
(cd app && flutter pub get --enforce-lockfile)
bash scripts/build-macos.sh
open "app/build/macos/Build/Products/Release/Collection Down.app"
```

脚本先生成双架构 Rust 静态库，再构建应用，逐一检查 arm64 和 x86_64 的桥接符号后才输出 ZIP。Dart 在运行时查找这些函数；不要在 Xcode 工程中覆盖 Debug 和 Release 配置中的 `DEAD_CODE_STRIPPING = NO`，否则可能打包成功但启动时找不到 `frb_get_rust_content_hash`。

应用名称由 `macos/Runner/Configs/AppInfo.xcconfig` 的 `PRODUCT_NAME` 统一指定。使用 Icon Composer 编辑 [AppIcon.icon](macos/Runner/AppIcon.icon) 中的卡片和箭头图层。Xcode 会一并生成旧版 macOS 使用的图标。

原生 Mac 窗口使用系统侧边栏、统一工具栏和搜索框。Windows 的 `--ui=macos` 只预览 Flutter 布局，不会加载 AppKit。修改窗口后，除 `flutter test --no-pub test/macos_window_test.dart` 外，也要用打包后的应用检查侧栏收放、搜索、返回、空下载页的“浏览资源”和外观切换。

### iPhone 和 iPad 模拟器

使用 Xcode 26 或更新版、Flutter、Rust 和 iOS 模拟器运行时。iOS 插件由 Swift Package Manager 管理。缺运行时可先在 Xcode 的 Settings → Components 里安装 iOS，或用 `xcodebuild -downloadPlatform iOS`。

在仓库根目录运行下列命令。准备步骤只生成模拟器的 Rust 静态库和 Flutter 插件配置，不需要开发者证书。如果 `xcode-select -p` 指向 Command Line Tools，先在当前终端执行 `export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer`（按实际 Xcode 路径调整），使后续的 `xcrun` 和 `xcodebuild` 也使用完整的 SDK。

```bash
bash scripts/build-ios.sh --prepare-simulator
open app/ios/Runner.xcworkspace
```

选中 Runner 方案，分别选 iPhone 和 iPad 模拟器。用 ⌘R 启动，⌘U 运行测试。也可以用 `xcrun simctl list devices available` 选取 UDID，再运行：

```bash
xcodebuild -workspace app/ios/Runner.xcworkspace -scheme Runner \
  -destination "platform=iOS Simulator,id=$UDID" \
  -parallel-testing-enabled NO -only-testing:RunnerUITests test
```

建议用独立模拟器。XCUITest 覆盖旋转、资料库收放、标签切换、ID 校验、本地 CSV 筛选、外观和覆盖开关，截图保留在测试报告中。测试会切换设置并还原，不提交下载。布局和动画测试在 app 目录运行 `flutter test --no-pub test/ios_layout_test.dart test/apple_progress_test.dart`。

- iOS 26 及以后由 UIKit 提供原生标签栏、分段控件和玻璃材质；旧版使用系统控件和模糊材质。内容列表保持不透明。高度不足 500 pt 时保留紧凑导航，避免 iPhone 横屏出现平板侧栏。iPad 直接输入 ID 时不保留空的结果栏。
- 验证 ID 输入时，iPhone 使用数字键盘；iPad 使用带搜索键的数字及符号布局，避免数字弹窗拦截点按。点右上角收起键盘后，应保留输入内容；再次搜索进入详情时，不应残留搜索框。
- iOS 视频优先用 AVKit 播放 MP4、M4V 和 MOV；WebM 或系统播放器无法载入的资源用 media_kit 和备用线路。联网检查时，选择含视频的资源，核对文件列表、播放、暂停、继续、关闭返回和图片预览。进入确认下载页即可取消，无需实际下载。
- 更新播放器时保持 `media_kit_video` 和 `media_kit_libs_ios_video` 使用同一版本的 Swift 包；缺少配套包时视频插件只编译空实现。更新依赖后或在使用独立 Command Line Tools 的环境执行 `flutter pub get` 后，重新运行准备步骤。
- iOS 与 macOS 共用 [Icon Composer 图标源文件](macos/Runner/AppIcon.icon)。完整的真机与模拟器打包仍使用不带参数的 `bash scripts/build-ios.sh`。

### Windows 和 Android

在仓库根目录打开 PowerShell。当前验证环境为 Flutter 3.50.1、Dart 3.14、Rust 1.99.1、JDK 21。Windows 需安装 Visual Studio 的“使用 C++ 的桌面开发”工作负载与 Windows SDK。Android 需安装 Android SDK、NDK 27.3.13750724 和 CMake，测试所用的 Android SDK CMake 版本为 3.22.1。用 `flutter doctor -v` 检查本地 SDK 路径和编译器。

```powershell
rustup toolchain install stable-x86_64-pc-windows-msvc
rustup target add --toolchain stable-x86_64-pc-windows-msvc aarch64-linux-android x86_64-linux-android
cargo +stable-msvc install cargo-ndk --version 4.1.2 --locked
.\scripts\build-gui.ps1 -AndroidAbi both
```

仅构建 Windows 时只需第一条 Rust 安装命令和 `.\scripts\build-gui.ps1 -Platform windows`。仅构建手机 APK 时可用 `.\scripts\build-gui.ps1 -Platform android -AndroidAbi arm64`。脚本会恢复 PowerShell 原先的工具链和工作目录。

产物放在根目录的 `dist`。每个包旁边有一份 SHA-256 文件。解压 Windows ZIP 时保留完整的 DLL、`data` 和资源目录。Android 实机使用 `arm64` 包，x86_64 模拟器使用 `x64` 包。首版最低 Android 版本为 10，未提供 32 位包。

Windows ZIP 未做代码签名。Android 默认使用本机的调试密钥，适合本地测试。如果已有正式签名密钥，在 `app/android/key.properties` 中设置 `storeFile`、`storePassword`、`keyAlias` 和 `keyPassword`。相对的密钥路径以 `app/android` 为基准。请勿提交密钥和密码文件。

### Windows 原生播放与 CI 验收

x64 和 ARM64 使用同一份 `pubspec.lock`。两者都使用 libmpv 的 D3D11 共享纹理接口，默认自动选择解码方式。解码和渲染彼此独立：软件解码也可以通过 D3D11 显示。D3D11 初始化失败时插件可以回退到软件渲染。

在**对应架构**的 Windows 上构建。x64 使用上方工具链；ARM64 需原生 ARM64 Flutter、Visual Studio ARM64 C++ 工具、原生 Rust 及 `aarch64-pc-windows-msvc` 目标。关闭已启动的 Collection Down，在仓库根目录运行：

```powershell
$arch = "arm64" # 在 x64 主机上改成 "x64"
.\scripts\build-gui.ps1 -Platform windows -WindowsArch $arch
.\scripts\test-windows-playback.ps1 -Arch $arch
```

- 验收从 `dist` 中选取该架构唯一的 GUI ZIP。若有多版，先移走旧包。脚本在临时目录解压，检查二进制架构、libmpv 哈希和旧 ANGLE 残留，再以 `--verify-playback` 启动包内 EXE，不打开用户下载数据库。
- D3D11 和强制软件渲染分别打开[同一测试信号](../scripts/fixtures/README.md)。核对渲染器日志、暂停跳转及缩放后的红蓝帧和 440 Hz 音频。失败时看 Actions 中的架构、进程、像素和音频记录；不要用外部播放器、进度条或空音频设备代替。
- 成功生成绑定 ZIP 摘要的 `.verified.json`。任一架构构建失败、缺少通过报告、摘要不符、黑屏、静音或超时都会阻止整个 Release 草稿。报告只留在 Actions，不进入 Release。可用 Python 3.11+ 运行 `python scripts/test-release.py` 和 `python scripts/test-playback.py` 演练异常，不创建标签或发布。
- 真机补测：分别从详情与下载历史预览，检查硬件解码、扬声器、全屏、键盘、快速切换与关闭重开。自动验收不证明物理 GPU 硬解或音频端点可用。
- 升级播放器时同步更新 `pubspec.yaml` 中播放器相关 Git 包的固定提交、锁文件和 `scripts/check-windows-package.ps1` 的两份 DLL 摘要。当前基于 [media_kit #1481](https://github.com/media-kit/media-kit/pull/1481) 与 [20261123 SDK](https://github.com/media-kit/libmpv-win32-video-cmake/releases/tag/20261123)。更新后重新验证所有平台；回退需同步恢复依赖、CMake 和对应校验逻辑。

## 使用与交互

- macOS 在侧边栏切换搜索方式，按 `⌘F` 聚焦搜索框，输入后按回车。用 `⌘[` 从详情返回，`⌘R` 刷新或停止加载，`⌘J` 查看下载，`⌘,` 打开设置，`⌥⌘S` 收放侧边栏。详情页底部显示选择计数和下载按钮。
- Windows 使用 Flutter 和 Fluent UI。标题栏中的菜单按钮或 `Alt+M` 可以收放导航栏。最小化保留任务栏按钮和正在运行的任务。关闭时如有活动下载或无法保存的设置，选择“返回”可继续使用，选择“退出”才会关闭进程。
- 设置自动保存，主题随选择立即切换。Android、iOS、macOS 和 Linux 的开关、目录选择和数字步进器在修改时写入配置。Windows 的数字输入在停输 400 毫秒、失去焦点或按 `Ctrl+S` 后尝试保存。校验失败会保留输入并显示范围，写入失败可重试。
- `Ctrl+L`、`Ctrl+J`、`Ctrl+,` 分别打开搜索、下载和设置，`F5` 刷新搜索或详情。详情页按 `Shift+F10` 打开资源菜单，`Ctrl+A` 全选，`Ctrl+D` 核对下载。视频预览支持空格暂停或播放、左右方向键跳转、`M` 静音。
- 搜索页可选择或拖入分享二维码图片，也可用 `Ctrl+V` 粘贴截图。只解析哔哩哔哩收藏集的 `digital-card/home?act_id=…` 和装扮的 `suit/detail?id=…` 链接，`b23.tv` 短链接只解析一次跳转。图片在本机识别，普通文本粘贴仍由输入框处理。
- Windows 和 Android 的关键词搜索共用瀑布流。页面接近末尾时追加下一批，按资源类型和 ID 去重，空批次或整批重复时停止。CSV 按列表追加，达到本地索引总数时停止。续载失败后已加载内容仍可用，用户可点击“重试”。
- Windows 详情页默认按原目录顺序显示分组网格。点击分类标题可折叠，勾选分类会选中该分类自身和所有子项中的资源，包括折叠部分。切换到列表视图会保留勾选和折叠状态。
- 双栏模式下，单击网格卡片可切换勾选并查看右侧文件，双击可直接预览。窄窗口下单击卡片打开文件列表，通过右上角复选框勾选。点击文件行任意位置或聚焦后按 `Enter` 可预览，按 `Esc` 或点击半透明背景关闭。图片预览支持左右方向键切换同组文件。
- 下载页沿用紧凑的任务分组。底部浮动工具栏提供全部暂停、全部继续、重试失败项、清除历史和排序。下载页和设置页均可打开下载目录。
- Windows 鼠标滚轮每格有短暂缓动，关闭系统动画后直接定位。
- 封面和资源缩略图按控件宽度和屏幕像素比选择尺寸。在 B 站图片主机的 `/bfs/` 路径上，例如原链接以 `.png` 结尾，列表可请求 `.png@96w_144h.webp`。完整预览和下载使用原资源。缩放请求被明确拒绝时可回退到原地址，网络错误或限流时保留占位，避免额外下载大文件。

## 日常开发

CMake 和 Gradle 会在构建时调用 Cargo 并把相应架构的动态库放入应用包。常规构建使用仓库中已有的桥接代码。只有修改 Rust 对外接口时才需要重新生成。

```powershell
$env:RUSTUP_TOOLCHAIN = "stable-x86_64-pc-windows-msvc"
Set-Location app
flutter pub get --enforce-lockfile
flutter run -d windows
# Android 可用 flutter devices 查看设备 ID，然后执行 flutter run -d 设备ID
```

在 `app` 目录重新生成桥接代码和图标时可分别运行这些命令。

```powershell
cargo install cargo-expand --version 1.0.130 --locked
cargo install flutter_rust_bridge_codegen --version 2.13.0 --locked
flutter_rust_bridge_codegen generate
flutter test --no-pub tool/icons_test.dart
```

## 验证

从仓库根目录运行。Rust 工作区包含访问 B 站的接口测试，离线时可给测试命令增加 `-- --skip bili::core::tests`。

```powershell
$env:RUSTUP_TOOLCHAIN = "stable-x86_64-pc-windows-msvc"
cargo fmt --all --check
cargo clippy --workspace --locked --all-targets -- -D warnings
cargo test --workspace --locked
cargo build --locked -p collection_bridge
Set-Location app
flutter analyze --no-pub
flutter test --no-pub
flutter test --no-pub --dart-define=BRIDGE_DLL=../target/debug/collection_bridge.dll --dart-define=LIVE_CATALOG=true test/native_test.dart
```

默认 Flutter 测试不依赖真实网络。最后一条命令会调用真实 DLL，检查 CSV、关键词搜索、收藏集与装扮详情、下载确认、视频链接，以及两档缩略图与完整原图的尺寸、缓存路径与字节数。它使用 `target` 下独立的数据目录，读取现有配置，不写入用户下载目录。界面测试可加 `--dart-define=UI_SCREENSHOTS=true` 导出各尺寸界面到 `target`，本地可用字体会影响截图。

[Windows 界面自查](../docs/windows-ui-verification.md)记录了两轮报告、侧栏动画的逐帧检查、键盘路径、截图及尚未完成的实机验证。

## 代码和数据

| 模块 | 职责 |
| --- | --- |
| `crates/core` | 两种界面共用的接口、资源树、分片和动画渲染。启用 `gui` 后提供 SQLite 任务表和预览缓存 |
| `crates/tui` | 终端前端及独立调度循环，保留根目录的 `cargo run --locked --release` 用法 |
| `app/rust` | Flutter Rust Bridge、Tokio 运行时、队列事件流和 Android JNI 入口 |
| `app/lib/core` | Riverpod 状态、查询取消、资源多选、任务控制和设置 |
| `app/lib/platforms` | Fluent 导航与快捷键、Material 3 手机底栏与平板侧栏 |
| `app/lib/features` | 搜索、详情、预览、下载和设置 |
| `app/windows/runner` | 单实例、窗口标题栏与系统命令、拖放、剪贴板、DPI 和关闭行为 |
| `app/android/app/src/main/kotlin` | 用户发起的数据传输任务、前台服务、进度通知、MediaStore 及 SAF 目录授权 |

Windows 与终端版共用 `collection-down-rs/config.toml`。应用数据目录另存主题、`tasks.sqlite` 和 `previews`。Android 的配置、任务数据库及临时分片放在应用私有空间。默认公开目录是 `Download/Collection Down`，只有下载和渲染完成的文件才会导出。自定义目录使用系统授权，并按任务保存所选位置。授权失效或空间不足时，先修复授权或空间，再在下载页重试。

Android 14 及以上使用用户发起的数据传输任务，Android 10 至 13 使用 `dataSync` 前台服务。应用切至后台时下载由系统组件维护。通知被拒绝时可在应用的下载页查看进度。网络中断后的调度受系统控制。手动暂停保留断点，取消会清理分片。强行停止进程或重启设备后，重新打开应用可检查和恢复队列。应用卸载会清除私有数据。
