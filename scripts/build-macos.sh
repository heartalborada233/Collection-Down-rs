#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p dist
out="$PWD/dist/Collection-Down-$(awk '/^version:/ {split($2,v,"+");print v[1]}' app/pubspec.yaml)"
rustup target add aarch64-apple-darwin x86_64-apple-darwin
# Match Runner's deployment target for Rust and its native dependencies.
export MACOSX_DEPLOYMENT_TARGET=12.0
for arch in aarch64 x86_64; do
  cargo rustc --locked --release -p collection_bridge --lib --crate-type staticlib --target "$arch-apple-darwin"
done
lipo -create target/{aarch64,x86_64}-apple-darwin/release/libcollection_bridge.a -output app/macos/libcollection_bridge.a
cd app
flutter build macos --release
bundle=build/macos/Build/Products/Release/collection_down.app
lipo "$bundle/Contents/MacOS/collection_down" -verify_arch arm64 x86_64
executable="$bundle/Contents/MacOS/collection_down"
for arch in arm64 x86_64; do
  # SwiftPM may silently build media_kit_video's stub without its sibling SDK.
  imports=$(xcrun nm -arch "$arch" -u "$executable" | awk '{print $NF}')
  if ! grep -Fxq '_mpv_render_context_create' <<<"$imports"; then
    echo "Missing native video renderer on $arch (check media_kit_libs_macos_video)" >&2
    exit 1
  fi
done
ditto -c -k --keepParent "$bundle" "$out-macos-universal.zip"

