#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
version=$(python3 scripts/stage-release.py --gui-version)
machine=$(uname -m)
case "$machine" in
  x86_64) arch=x64 ;;
  aarch64) arch=arm64 ;;
  *) echo "Unsupported Linux architecture: $machine" >&2; exit 1 ;;
esac
mkdir -p dist
out="$PWD/dist/Collection-Down-$version"
sudo apt-get update
sudo apt-get install -y clang cmake ninja-build pkg-config libgtk-3-dev liblzma-dev libmpv-dev libayatana-appindicator3-dev
cargo build --release --locked -p collection_bridge
cd app
flutter build linux --release
bundle="build/linux/$arch/release/bundle"
cp ../target/release/libcollection_bridge.so "$bundle/lib/"
test -x "$bundle/collection_down"
tar czf "$out-linux-$arch.tar.gz" -C "$bundle" .
ln -s collection_down "$bundle/AppRun"
cp linux/collection_down.png "$bundle/collection_down.png"
cat > "$bundle/collection_down.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=Collection Down
Exec=collection_down
Icon=collection_down
Categories=Network;
EOF
curl -fL https://github.com/AppImage/appimagetool/releases/download/continuous/appimagetool-$machine.AppImage -o build/appimagetool
chmod +x build/appimagetool
ARCH="$machine" build/appimagetool --appimage-extract-and-run "$bundle" "$out-linux-$arch.AppImage"

