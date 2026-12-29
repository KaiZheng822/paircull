#!/bin/bash
set -eu
cd "$(dirname "$0")"
mkdir -p .build/release
tmp=$(mktemp -d .build/release/stage.XXXXXXXX)
trap 'rm -rf "$tmp"' EXIT
./build.sh
swiftc -module-cache-path .build/cache Catalog.swift Batch.swift Tests/main.swift -o "$tmp/test"
"$tmp/test"
for arch in arm64 x86_64; do
  swiftc -target "$arch-apple-macosx13.0" -O -module-cache-path .build/cache Catalog.swift Batch.swift Viewer.swift Grid.swift main.swift -o "$tmp/$arch"
done
app="$tmp/PairCull.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp .build/PairCull.app/Contents/Resources/PairCull.icns "$app/Contents/Resources/"
cp .build/PairCull.app/Contents/Info.plist "$app/Contents/"
plutil -replace LSMinimumSystemVersion -string 13.0 "$app/Contents/Info.plist"
lipo -create "$tmp/arm64" "$tmp/x86_64" -output "$app/Contents/MacOS/PairCull"
codesign --force --sign - "$app"
codesign --verify --strict "$app"
version=$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")
zip=".build/release/PairCull-$version-macOS-universal.zip"
ditto -c -k --norsrc --keepParent "$app" "$zip"
shasum -a 256 "$zip"
