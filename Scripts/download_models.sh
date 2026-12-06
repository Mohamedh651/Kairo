#!/bin/bash
# Downloads the Apple MobileCLIP-S2 Core ML models used by Kairo for the photo check.
# These aren't committed to git — the text encoder weights alone are ~121MB,
# over GitHub's 100MB per-file limit — so this script fetches them straight
# from Apple's Hugging Face repo instead.
#
# Usage: ./Scripts/download_models.sh

set -e

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DEST="$REPO_ROOT/Kairo/ML/Resources"
BASE="https://huggingface.co/apple/coreml-mobileclip/resolve/main"

for pkg in mobileclip_s2_image mobileclip_s2_text; do
  echo "Downloading ${pkg}.mlpackage..."
  mkdir -p "$DEST/${pkg}.mlpackage/Data/com.apple.CoreML/weights"
  curl -sL "$BASE/${pkg}.mlpackage/Manifest.json" -o "$DEST/${pkg}.mlpackage/Manifest.json"
  curl -sL "$BASE/${pkg}.mlpackage/Data/com.apple.CoreML/model.mlmodel" -o "$DEST/${pkg}.mlpackage/Data/com.apple.CoreML/model.mlmodel"
  curl -sL "$BASE/${pkg}.mlpackage/Data/com.apple.CoreML/weights/weight.bin" -o "$DEST/${pkg}.mlpackage/Data/com.apple.CoreML/weights/weight.bin"
done

echo "Done. Models are in $DEST"
