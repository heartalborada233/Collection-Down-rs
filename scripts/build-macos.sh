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
ditto -c -k --keepParent "$bundle" "$out-macos-universal.zip"

