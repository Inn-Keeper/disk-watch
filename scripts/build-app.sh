#!/bin/bash
# Builds "build/Disk Watch.app". Pass --native to build only for this Mac.
set -euo pipefail
cd "$(dirname "$0")/.."

arch=(--arch arm64 --arch x86_64)
if [[ "${1:-}" == "--native" ]]; then arch=(--arch "$(uname -m)"); fi

swift build -c release "${arch[@]}"
bin="$(swift build -c release "${arch[@]}" --show-bin-path)/DiskWatch"

version=0.1.0
app="build/Disk Watch.app"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS"
cp "$bin" "$app/Contents/MacOS/DiskWatch"
cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key><string>DiskWatch</string>
    <key>CFBundleIdentifier</key><string>com.innkeeper.diskwatch</string>
    <key>CFBundleName</key><string>Disk Watch</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>$version</string>
    <key>CFBundleVersion</key><string>1</string>
    <key>LSMinimumSystemVersion</key><string>14.0</string>
    <key>LSUIElement</key><true/>
</dict>
</plist>
PLIST
codesign --force --sign - "$app"
echo "Built $app"

# No version in the name, so the README's download link always gets the newest release.
zip="build/Disk-Watch.zip"
rm -f "$zip"
ditto -c -k --keepParent "$app" "$zip"
echo "Zipped $zip"
