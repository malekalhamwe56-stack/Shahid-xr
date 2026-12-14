#!/bin/bash
# Fast compile of everything, without building the app. Used on the probe branch only.
set -uo pipefail
OUT="${RUNNER_TEMP:-/tmp}/tc"
mkdir -p "$OUT"
check() {
  local sdk=$1 target=$2; shift 2
  local SDKPATH
  SDKPATH=$(xcrun --sdk "$sdk" --show-sdk-path)
  echo "=== CORE $sdk"
  xcrun swiftc -emit-module -parse-as-library -swift-version 6 -sdk "$SDKPATH" -target "$target" "$@" \
    -module-name ShahidCore -emit-module-path "$OUT/$sdk/ShahidCore.swiftmodule" Core/Sources/ShahidCore/*.swift 2>&1 \
    | grep -E "(error|warning):" | sort -u | head -60
  echo "=== APP $sdk"
  find App -name '*.swift' -print0 | xargs -0 xcrun swiftc -emit-sil -o /dev/null -wmo -parse-as-library -swift-version 6 \
    -sdk "$SDKPATH" -target "$target" "$@" -module-name ShahidXR -I "$OUT/$sdk" 2>&1 \
    | grep -E "(error|warning):" | sed "s|$PWD/||" | sort -u | head -90
}
mkdir -p "$OUT/iphoneos" "$OUT/iphonesimulator"
check iphoneos arm64-apple-ios26.0
check iphonesimulator arm64-apple-ios26.0-simulator -D DEBUG
echo "=== METAL"
for f in App/Engine/*.metal; do xcrun -sdk iphoneos metal -c "$f" -o /dev/null 2>&1 | grep -E "(error|warning):" | head -20; done
echo "=== TESTS"
swift test --package-path Core 2>&1 | grep -E "DIAG|error:|warning:|failed|passed|Executed|Test run" | grep -v "^Test Case.*passed" | sort -u | head -60
echo "=== DONE"
