#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
out="${1:-$PWD/build}"
mkdir -p "$out"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
flags=(-target "$(uname -m)-apple-macos15.0" -swift-version 5)
# Mixed Command Line Tools installs sometimes have two copies of SwiftBridging.
inc="$(xcode-select -p)/usr/include/swift"
if grep -q SwiftBridging "$inc/module.modulemap" 2>/dev/null && grep -q SwiftBridging "$inc/bridging.modulemap" 2>/dev/null; then
  touch "$tmp/empty"
  printf '{"version":0,"roots":[{"type":"file","name":"%s/bridging.modulemap","external-contents":"%s/empty"}]}' "$inc" "$tmp" > "$tmp/map.yaml"
  flags+=(-vfsoverlay "$tmp/map.yaml" -Xcc -ivfsoverlay -Xcc "$tmp/map.yaml")
fi
app="$out/LightSnap.app/Contents"
mkdir -p "$app/MacOS" "$app/Resources"
cp Info.plist "$app/"
cp -R Resources/*.lproj "$app/Resources/"
swiftc "${flags[@]}" -O -whole-module-optimization Sources/*.swift -o "$app/MacOS/LightSnap"
if [ ! -e "$app/Resources/AppIcon.icns" ]; then
  swiftc "${flags[@]}" Icon.swift -o "$tmp/icon"
  "$tmp/icon" "$tmp/mark.png"
  mkdir "$tmp/Light.iconset"
  for n in 16 32 128 256 512; do
    sips -z $n $n "$tmp/mark.png" --out "$tmp/Light.iconset/icon_${n}x$n.png" >/dev/null
    sips -z $((2*n)) $((2*n)) "$tmp/mark.png" --out "$tmp/Light.iconset/icon_${n}x$n@2x.png" >/dev/null
  done
  iconutil -c icns "$tmp/Light.iconset" -o "$app/Resources/AppIcon.icns"
fi
codesign --force --sign - --identifier org.lightsnap.capture "$out/LightSnap.app"
codesign --verify --strict "$out/LightSnap.app"
"$app/MacOS/LightSnap" --test
