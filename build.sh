#!/bin/bash
set -eu
cd "$(dirname "$0")"
app=".build/PairCull.app/Contents"
mkdir -p "$app/MacOS" "$app/Resources"
icons=".build/PairCull.iconset"
mkdir -p "$icons"
for size in 16 32 128 256 512; do
  sips -z "$size" "$size" Icon.png --out "$icons/icon_${size}x${size}.png" >/dev/null
  sips -z "$((size*2))" "$((size*2))" Icon.png --out "$icons/icon_${size}x${size}@2x.png" >/dev/null
done
swift -module-cache-path .build/cache PackIcon.swift "$icons" "$app/Resources/PairCull.icns"
swiftc -O -module-cache-path .build/cache Catalog.swift Batch.swift Viewer.swift Grid.swift main.swift -o "$app/MacOS/PairCull"
cat > "$app/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>org.paircull.viewer</string>
<key>CFBundleIconFile</key><string>PairCull.icns</string>
<key>CFBundleName</key><string>PairCull</string>
<key>CFBundleExecutable</key><string>PairCull</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>0.2.1</string>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
codesign --force --sign - .build/PairCull.app
