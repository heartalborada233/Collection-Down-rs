#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p dist
out="$PWD/dist/Collection-Down-$(awk '/^version:/ {split($2,v,"+");print v[1]}' app/pubspec.yaml)"
sudo apt-get update
sudo apt-get install -y clang cmake ninja-build pkg-config libgtk-3-dev liblzma-dev libmpv-dev libayatana-appindicator3-dev
cargo build --release --locked -p collection_bridge
cd app
flutter build linux --release
bundle=build/linux/x64/release/bundle
cp ../target/release/libcollection_bridge.so "$bundle/lib/"
test -x "$bundle/collection_down"
tar czf "$out-linux-x64.tar.gz" -C "$bundle" .
ln -s collection_down "$bundle/AppRun"
cp macos/Runner/Assets.xcassets/AppIcon.appiconset/app_icon_256.png "$bundle/collection_down.png"
cat > "$bundle/collection_down.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=Collection Down
Exec=collection_down
Icon=collection_down
Categories=Network;
EOF
curl -fL https://github.com/AppImage/appimagetool/releases/download/continuous/appimagetool-x86_64.AppImage -o build/appimagetool
chmod +x build/appimagetool
ARCH=x86_64 build/appimagetool --appimage-extract-and-run "$bundle" "$out-linux-x64.AppImage"

