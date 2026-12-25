#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
out="$PWD/.build/release"
bundle="$PWD/.build/QuotaTwin.app"
mkdir -p "$out"
codesign --verify --deep --strict "$bundle"
lipo "$bundle/Contents/MacOS/AIQuotaBar" -verify_arch arm64 x86_64
zip="$out/QuotaTwin-v1.0.0-macos-universal.zip"
ditto -c -k --sequesterRsrc --keepParent "$bundle" "$zip"
verify=$(mktemp -d "$out/verify.XXXXXX")
trap 'rm -rf "$verify"' EXIT
ditto -x -k "$zip" "$verify"
codesign --verify --deep --strict "$verify/QuotaTwin.app"
for path in Contents/MacOS/AIQuotaBar Contents/Info.plist Contents/Resources/AppIcon.icns; do
    cmp "$bundle/$path" "$verify/QuotaTwin.app/$path"
    cmp "$HOME/Applications/QuotaTwin.app/$path" "$verify/QuotaTwin.app/$path"
    shasum -a 256 "$HOME/Applications/QuotaTwin.app/$path" "$verify/QuotaTwin.app/$path"
done
(cd "$out" && shasum -a 256 "$(basename "$zip")" > SHA256SUMS.txt)
echo "$zip"
