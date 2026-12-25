#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
out="$PWD/.build"
bundle="$out/QuotaTwin.app"
install="$HOME/Applications/QuotaTwin.app"
mkdir -p "$out/ModuleCache" "$out/tmp" "$bundle/Contents/MacOS" "$bundle/Contents/Resources"
export TMPDIR=.build/tmp/
flags=(-swift-version 5 -target "$(uname -m)-apple-macos14.0" -module-cache-path "$out/ModuleCache")
common=(Sources/CLI.swift Sources/Quota.swift Sources/NativeUsage.swift Sources/Collectors.swift Sources/Monitor.swift Sources/Rings.swift Sources/Popover.swift Sources/QuotaPanel.swift)
swiftc "${flags[@]}" "${common[@]}" Tests/QuotaTests.swift -o "$out/QuotaTests"
"$out/QuotaTests"
swiftc "${flags[@]}" Sources/CLI.swift Sources/Quota.swift Sources/NativeUsage.swift Sources/Collectors.swift Tests/LiveCheck.swift -o "$out/LiveCheck"
swiftc "${flags[@]}" "${common[@]}" Tests/Render.swift -o "$out/Render"
for arch in arm64 x86_64; do
    swiftc -swift-version 5 -target "$arch-apple-macos14.0" -module-cache-path "$out/ModuleCache" "${common[@]}" Sources/StatusBar.swift Sources/App.swift -o "$out/AIQuotaBar-$arch"
done
lipo -create "$out/AIQuotaBar-arm64" "$out/AIQuotaBar-x86_64" -output "$bundle/Contents/MacOS/AIQuotaBar"
ln -sf AIQuotaBar "$bundle/Contents/MacOS/quotatwin"
cp Assets/AppIcon.icns "$bundle/Contents/Resources/AppIcon.icns"
cp Info.plist "$bundle/Contents/Info.plist"
plutil -lint "$bundle/Contents/Info.plist"
codesign --force --sign - --identifier local.ai.quotabar "$bundle"
codesign --verify --deep --strict "$bundle"
previous=""
if [[ -e "$install" ]]; then
    [[ ! -L "$install" && "$(plutil -extract CFBundleIdentifier raw "$install/Contents/Info.plist")" == "local.ai.quotabar" ]]
    if diff -qr "$bundle" "$install" >/dev/null; then
        codesign --verify --deep --strict "$install"
        echo "已验证 $install"
        python3 scripts/migrate-install.py
        ./scripts/link-cli.sh "$install"
        exit 0
    fi
    if pgrep -x AIQuotaBar >/dev/null; then
        echo "请先退出 QuotaTwin 再安装更新。" >&2
        exit 2
    fi
    previous=$(mktemp -d "$out/install.XXXXXX")
    mv "$install" "$previous/QuotaTwin.app"
fi
if ditto "$bundle" "$install" && codesign --verify --deep --strict "$install"; then
    if [[ -n "${previous:-}" ]]; then rm -rf "$previous"; fi
else
    if [[ -n "${previous:-}" ]]; then
        if [[ -e "$install" ]]; then mv "$install" "$previous/incomplete"; fi
        mv "$previous/QuotaTwin.app" "$install"
    fi
    exit 1
fi
echo "已验证 $install"

python3 scripts/migrate-install.py

./scripts/link-cli.sh "$install"
