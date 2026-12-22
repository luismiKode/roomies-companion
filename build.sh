#!/usr/bin/env bash
# build.sh   Deja en build/ «Roomies for Mac.app» (Apple Silicon e Intel) y el DMG para compartir, y pasa las pruebas.
# Firma «ad hoc»: funciona, pero en otros Macs hay que abrirla la primera vez desde Ajustes.
set -euo pipefail
D="$(cd "$(dirname "$0")" && pwd)"; N="Roomies for Mac"; A="$D/build/$N.app"
V="$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$D/recursos/Info.plist")"; DMG="$D/build/$N $V.dmg"
rm -rf "$D/build"; mkdir -p "$A/Contents/MacOS" "$A/Contents/Resources"
for a in arm64 x86_64; do
    swiftc -O -swift-version 5 -enable-bare-slash-regex -D MENU -module-name Roomies -target "$a-apple-macos14" "$D"/Sources/*.swift -o "$D/build/$a"
done
lipo -create "$D/build/arm64" "$D/build/x86_64" -output "$A/Contents/MacOS/$N"; strip -x "$A/Contents/MacOS/$N"; rm "$D/build/arm64" "$D/build/x86_64"
cp "$D/recursos/Info.plist" "$A/Contents/"; cp "$D/recursos/AppIcon.icns" "$D/LICENSE" "$A/Contents/Resources/"
xattr -cr "$A"; codesign --force --sign - "$A"; codesign --verify --strict "$A"
"$A/Contents/MacOS/$N" --prueba
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
ditto "$A" "$T/$N.app"; ln -s /Applications "$T/Applications"; cp "$D/recursos/How to open.txt" "$T/"
hdiutil create -quiet -fs HFS+ -format UDZO -volname "$N" -srcfolder "$T" "$DMG"; echo "$DMG"
