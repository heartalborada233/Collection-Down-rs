#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
version=$(python3 scripts/stage-release.py --gui-version)

if [[ $# -gt 1 || ( $# -eq 1 && $1 != --prepare-simulator ) ]]; then
  echo "Usage: bash scripts/build-ios.sh [--prepare-simulator]" >&2
  exit 2
fi
# Keep the system-wide toolchain unchanged on Macs using standalone CLT.
if [[ -z "${DEVELOPER_DIR:-}" && "$(xcode-select -p 2>/dev/null || true)" == */CommandLineTools && -d /Applications/Xcode.app ]]; then
  export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
fi
(cd app && flutter pub get --enforce-lockfile)

targets=(aarch64-apple-ios-sim x86_64-apple-ios)
if [[ $# -eq 0 ]]; then
  targets+=(aarch64-apple-ios)
fi
rustup target add "${targets[@]}"
# Match Runner's deployment target for Rust and its native dependencies.
export IPHONEOS_DEPLOYMENT_TARGET=15.0
for arch in "${targets[@]}"; do
  cargo rustc --locked --release -p collection_bridge --lib --crate-type staticlib --target "$arch"
done
lipo -create target/{aarch64-apple-ios-sim,x86_64-apple-ios}/release/libcollection_bridge.a -output app/ios/simulator.a

if [[ ${1:-} == --prepare-simulator ]]; then
  # Resolve Flutter plugins and create the workspace without a device build,
  # signing or an archive. Xcode builds Runner when the user runs or tests it.
  (cd app && flutter build ios --build-name="${version%%-*}" --simulator --debug --config-only --no-pub)
  exit 0
fi

mkdir -p dist
out="$PWD/dist/Collection-Down-$version"
cp target/aarch64-apple-ios/release/libcollection_bridge.a app/ios/device.a
cd app
flutter build ios --build-name="${version%%-*}" --release --no-codesign --no-pub
ditto -c -k --keepParent build/ios/iphoneos/Runner.app "$out-ios-arm64-unsigned.zip"
flutter build ios --build-name="${version%%-*}" --simulator --debug --no-pub
ditto -c -k --keepParent build/ios/iphonesimulator/Runner.app "$out-ios-simulator.zip"
