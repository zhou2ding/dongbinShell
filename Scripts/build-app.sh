#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
root="$PWD"
cache="$root/.build-cache"
mkdir -p "$cache/modules"

export CLANG_MODULE_CACHE_PATH="$cache/modules"
export SWIFTPM_MODULECACHE_OVERRIDE="$cache/modules"
swift_args=(--build-system native --disable-sandbox --cache-path "$cache" --config-path "$cache/config" -c release)
swift build "${swift_args[@]}"
binary_dir="$(swift build "${swift_args[@]}" --show-bin-path)"
app="$root/dist/dongbinShell.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
install -m 755 "$binary_dir/dongbinShell" "$app/Contents/MacOS/dongbinShell"
install -m 755 "$binary_dir/SSHAskPass" "$app/Contents/MacOS/SSHAskPass"
codesign --force --sign - "$app/Contents/MacOS/SSHAskPass"
install -m 644 Scripts/Info.plist "$app/Contents/Info.plist"
install -m 644 LICENSE "$app/Contents/Resources/LICENSE"
install -m 644 .build/checkouts/SwiftTerm/LICENSE "$app/Contents/Resources/SwiftTerm-LICENSE"

iconset="$(mktemp -d "$cache/app-icon.XXXXXX")"
trap 'rm -r "$iconset"' EXIT
mkdir "$iconset/AppIcon.iconset"
for size in 16 32 128 256 512; do
    sips -z "$size" "$size" Assets/AppIcon.png \
        --out "$iconset/AppIcon.iconset/icon_${size}x${size}.png" >/dev/null
    sips -z "$((size * 2))" "$((size * 2))" Assets/AppIcon.png \
        --out "$iconset/AppIcon.iconset/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns "$iconset/AppIcon.iconset" -o "$app/Contents/Resources/AppIcon.icns"
codesign --force --sign - "$app"
codesign --verify --strict "$app"
printf '\n%s\n' "$app"
