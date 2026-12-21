#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p dist
out="$PWD/dist/Collection-Down-$(awk '/^version:/ {split($2,v,"+");print v[1]}' app/pubspec.yaml)"
rustup target add aarch64-apple-ios aarch64-apple-ios-sim x86_64-apple-ios
# Match Runner's deployment target for Rust and its native dependencies.
export IPHONEOS_DEPLOYMENT_TARGET=15.0
for arch in aarch64-apple-ios aarch64-apple-ios-sim x86_64-apple-ios; do
  cargo rustc --locked --release -p collection_bridge --lib --crate-type staticlib --target "$arch"
done
cp target/aarch64-apple-ios/release/libcollection_bridge.a app/ios/device.a
lipo -create target/{aarch64-apple-ios-sim,x86_64-apple-ios}/release/libcollection_bridge.a -output app/ios/simulator.a
cd app
flutter build ios --release --no-codesign
ditto -c -k --keepParent build/ios/iphoneos/Runner.app "$out-ios-arm64-unsigned.zip"
flutter build ios --simulator --debug
ditto -c -k --keepParent build/ios/iphonesimulator/Runner.app "$out-ios-simulator.zip"

