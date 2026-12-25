#!/bin/bash
# Generates the Xcode project with a fixed, ready-made XcodeGen. Homebrew has none for Intel
# Macs and would spend about eight minutes compiling it.
set -euo pipefail

version=2.49.1
sha256=85a9fc411a8d0c1679093b9cd56f6cc4d6b360758eb8a0819cc730e10730f63b

folder=$(mktemp -d)
curl --fail --silent --show-error --location --retry 3 --output "$folder/xcodegen.zip" \
  "https://github.com/yonaskolb/XcodeGen/releases/download/$version/xcodegen.zip"
echo "$sha256  $folder/xcodegen.zip" | shasum -a 256 --check
unzip -q "$folder/xcodegen.zip" -d "$folder"
"$folder/xcodegen/bin/xcodegen" generate
