#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
Scripts/build.sh --universal
stage="$(mktemp -d "$PWD/.build/package-XXXXXX")"
trap 'rm -rf "$stage"' EXIT
ditto -x -k dist/Foxlet.zip "$stage/reopened"
app="$stage/reopened/Foxlet.app"
codesign --verify --deep --strict --verbose=2 "$app"
plutil -lint "$app/Contents/Info.plist"
for binary in MacOS/Foxlet Helpers/foxlet-bridge; do
    architectures="$(lipo -archs "$app/Contents/$binary")"
    [[ " $architectures " == *" arm64 "* && " $architectures " == *" x86_64 "* ]] || { echo "Missing architecture in $binary"; exit 1; }
    cmp "$app/Contents/$binary" "dist/Foxlet.app/Contents/$binary"
done
test -s "$app/Contents/Resources/AppIcon.icns"
cmp Docs/Guide.md "$app/Contents/Resources/Guide.md"
"$app/Contents/Helpers/foxlet-bridge" --help | grep -q 'foxlet-bridge status'
sourceDir="$stage/Foxlet-Source"
mkdir "$sourceDir"
cp -R Package.swift README.md .gitignore Sources Tests Scripts Docs Resources "$sourceDir/"
ditto -c -k --norsrc --keepParent "$sourceDir" dist/Foxlet-Source.zip
ditto -x -k dist/Foxlet-Source.zip "$stage/source-check"
diff -qr "$sourceDir" "$stage/source-check/Foxlet-Source"
( cd dist && shasum -a 256 Foxlet.zip Foxlet-Source.zip > SHA256SUMS && shasum -a 256 -c SHA256SUMS )
echo "Verified universal application and source archives."
