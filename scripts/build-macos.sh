#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
version=$(python3 scripts/stage-release.py --gui-version)
mkdir -p dist
out="$PWD/dist/Collection-Down-$version"
rustup target add aarch64-apple-darwin x86_64-apple-darwin
# Match Runner's deployment target for Rust and its native dependencies.
export MACOSX_DEPLOYMENT_TARGET=12.0
for arch in aarch64 x86_64; do
  cargo rustc --locked --release -p collection_bridge --lib --crate-type staticlib --target "$arch-apple-darwin"
done
lipo -create target/{aarch64,x86_64}-apple-darwin/release/libcollection_bridge.a -output app/macos/libcollection_bridge.a
cd app
flutter build macos --build-name="${version%%-*}" --release
app_name="Collection Down"
bundle="build/macos/Build/Products/Release/$app_name.app"
executable="$bundle/Contents/MacOS/$app_name"

for key in CFBundleName CFBundleDisplayName; do
  if [[ "$(plutil -extract "$key" raw "$bundle/Contents/Info.plist")" != "$app_name" ]]; then
    echo "Unexpected $key in $bundle" >&2
    exit 1
  fi
done
if [[ ! -s "$bundle/Contents/Resources/AppIcon.icns" ]]; then
  echo "Missing compiled macOS app icon" >&2
  exit 1
fi

# Dart resolves these at runtime. A universal executable can still link
# successfully if Xcode dead-strips the Rust bridge from either slice.
for arch in arm64 x86_64; do
  lipo "$executable" -verify_arch "$arch"
  # SwiftPM may silently build media_kit_video's stub without its sibling SDK.
  imports=$(xcrun nm -arch "$arch" -u "$executable" | awk '{print $NF}')
  if ! grep -Fxq '_mpv_render_context_create' <<<"$imports"; then
    echo "Missing native video renderer on $arch (check media_kit_libs_macos_video)" >&2
    exit 1
  fi
  exports=$(xcrun dyld_info -arch "$arch" -exports "$executable" | awk '{print $2}')
  for symbol in frb_get_rust_content_hash store_dart_post_cobject frb_init_frb_dart_api_dl \
                frb_create_shutdown_callback frb_pde_ffi_dispatcher_primary frb_pde_ffi_dispatcher_sync; do
    if ! grep -Fxq "_$symbol" <<< "$exports"; then
      echo "Missing Rust bridge export on $arch: $symbol" >&2
      exit 1
    fi
  done
done
ditto -c -k --keepParent "$bundle" "$out-macos-universal.zip"

