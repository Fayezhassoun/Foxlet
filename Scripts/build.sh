#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
export MACOSX_DEPLOYMENT_TARGET=15.0
mode=release
name=Foxlet
if [[ "$*" == *--debug* ]]; then mode=debug; name="Foxlet QA"; fi
mkdir -p .build/assets dist
asset=.build/assets
if [[ ! -f "$asset/AppIcon.icns" || Scripts/Icon.swift -nt "$asset/AppIcon.icns" || Sources/Foxlet/Artwork.swift -nt "$asset/AppIcon.icns" ]]; then
    swiftc -parse-as-library Sources/Foxlet/Artwork.swift Scripts/Icon.swift -o "$asset/draw-icon"
    "$asset/draw-icon" "$asset/AppIcon.iconset"
    iconutil -c icns "$asset/AppIcon.iconset" -o "$asset/AppIcon.icns"
fi

opts=(-c "$mode")
if [[ "$*" == *--universal* ]]; then opts+=(--arch arm64 --arch x86_64); fi
swift build "${opts[@]}"
bin=$(swift build "${opts[@]}" --show-bin-path)
app="dist/$name.app"
mkdir -p "$app/Contents"/{MacOS,Helpers,Resources}
cp Resources/Info.plist "$app/Contents/Info.plist"
if [[ $mode == debug ]]; then
    plutil -replace CFBundleIdentifier -string local.fox.FoxletQA "$app/Contents/Info.plist"
    plutil -replace CFBundleName -string 'Foxlet QA' "$app/Contents/Info.plist"
    plutil -replace CFBundleDisplayName -string 'Foxlet QA' "$app/Contents/Info.plist"
fi
cp "$asset/AppIcon.icns" "$app/Contents/Resources/"
cp "$bin/Foxlet" "$app/Contents/MacOS/Foxlet"
cp "$bin/foxlet-bridge" "$app/Contents/Helpers/foxlet-bridge"
cp Docs/Guide.md "$app/Contents/Resources/"
plutil -lint "$app/Contents/Info.plist"
if [[ "$*" == *--universal* ]]; then
    for binary in MacOS/Foxlet Helpers/foxlet-bridge; do
        architectures="$(lipo -archs "$app/Contents/$binary")"
        [[ " $architectures " == *" arm64 "* && " $architectures " == *" x86_64 "* ]] || { echo "Missing architecture in $binary"; exit 1; }
        echo "$binary ($architectures)"
    done
fi
codesign --force --sign - --timestamp=none "$app/Contents/Helpers/foxlet-bridge"
codesign --force --sign - --timestamp=none "$app"
codesign --verify --deep --strict --verbose=2 "$app"
if [[ "$mode" == release ]]; then
    ditto -c -k --sequesterRsrc --keepParent "$app" dist/Foxlet.zip
fi
printf 'Built %s/%s\n' "$PWD" "$app"
