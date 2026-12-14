#!/bin/bash
# Downloads the on-device depth model (Depth Anything V2 Small, Apache-2.0, converted by Apple)
# into App/Models, where Xcode compiles it into the app. Pinned to one revision and checked by size.
set -euo pipefail
REVISION=cfef6f6f2a70783dedc0bfae40cecbc2052285d3
BASE="https://huggingface.co/apple/coreml-depth-anything-v2-small/resolve/$REVISION/DepthAnythingV2SmallF16.mlpackage"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="$ROOT/App/Models/DepthAnythingV2SmallF16.mlpackage"

for file in Manifest.json Data/com.apple.CoreML/model.mlmodel Data/com.apple.CoreML/weights/weight.bin; do
  mkdir -p "$(dirname "$OUT/$file")"
  curl --fail --silent --show-error --location --retry 3 -o "$OUT/$file" "$BASE/$file"
done

size=$(wc -c < "$OUT/Data/com.apple.CoreML/weights/weight.bin")
if [ "$size" -lt 40000000 ]; then
  echo "::error::The depth model download is incomplete ($size bytes)"
  exit 1
fi
echo "Depth model ready: $size bytes of weights"
