#!/bin/bash
set -euo pipefail

# Dart native-asset hooks (e.g. objective_c) inherit PATH but not DEVELOPER_DIR.
# Keep SDK discovery on the Xcode running this build, even when xcode-select
# points to Command Line Tools. Only this target's derived files are touched.
if [[ -n "${DEVELOPER_DIR:-}" && "$(env -u DEVELOPER_DIR /usr/bin/xcode-select -p 2>/dev/null || true)" != "$DEVELOPER_DIR" ]]; then
  tools="$DERIVED_FILE_DIR/FlutterSDK"
  mkdir -p "$tools"
  printf '#!/bin/bash\nexport DEVELOPER_DIR=%q\nexec /usr/bin/xcrun "$@"\n' "$DEVELOPER_DIR" > "$tools/xcrun"
  chmod 755 "$tools/xcrun"
  export PATH="$tools:$PATH"
fi

exec /bin/sh "$FLUTTER_ROOT/packages/flutter_tools/bin/xcode_backend.sh" build
