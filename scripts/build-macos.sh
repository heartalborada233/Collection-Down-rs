#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p dist
out="$PWD/dist/Collection-Down-$(awk '/^version:/ {split($2,v,"+");print v[1]}' app/pubspec.yaml)"
rustup target add aarch64-apple-darwin x86_64-apple-darwin
for arch in aarch64 x86_64; do
  cargo build --locked --release -p collection_bridge --target "$arch-apple-darwin"
done
lipo -create target/{aarch64,x86_64}-apple-darwin/release/libcollection_bridge.a -output app/macos/libcollection_bridge.a
cd app
flutter build macos --release
bundle=build/macos/Build/Products/Release/collection_down.app
lipo -verify_arch arm64 x86_64 "$bundle/Contents/MacOS/collection_down"
ditto -c -k --keepParent "$bundle" "$out-macos-universal.zip"

