#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
export PATH="/usr/bin:/bin:/usr/sbin:/sbin:$PATH"
scripts/dependencies.sh
output="${UNMOOR_OUTPUT:-$PWD/.build/app}"
mkdir -p "$output/ModuleCache"
output=$(cd "$output" && pwd)
stage=$(mktemp -d "$output/stage.XXXXXX")
trap 'rm -rf "$stage"' EXIT
app="$stage/Unmoor.app"
mkdir -p "$app/Contents/"{MacOS,Resources,Frameworks}
deployment=$(awk '$1 == "MACOSX_DEPLOYMENT_TARGET" {print $3}' Config/Release.xcconfig)
version=$(awk '$1 == "MARKETING_VERSION" {print $3}' Config/Release.xcconfig)
build=$(awk '$1 == "CURRENT_PROJECT_VERSION" {print $3}' Config/Release.xcconfig)
sdk=$(xcrun --sdk macosx --show-sdk-path)
read -r -a arches <<< "${UNMOOR_ARCHS:-arm64 x86_64}"
bins=()
for arch in "${arches[@]}"; do
    dest="$stage/$arch"
    mkdir "$dest"
    flags=(-sdk "$sdk" -target "$arch-apple-macos$deployment" -swift-version 5 -module-cache-path "$output/ModuleCache" -O)
    xcrun swiftc "${flags[@]}" -parse-as-library -emit-module -emit-library -static -module-name UnmoorCore \
        Sources/UnmoorCore/*.swift -emit-module-path "$dest/UnmoorCore.swiftmodule" -o "$dest/libUnmoorCore.a"
    xcrun swiftc "${flags[@]}" -parse-as-library -module-name Unmoor -I "$dest" -L "$dest" -lUnmoorCore \
        -F "$PWD/.deps/sparkle" -framework Sparkle -Xlinker -rpath -Xlinker @executable_path/../Frameworks \
        Sources/Unmoor/*.swift -o "$dest/Unmoor"
    bins+=("$dest/Unmoor")
done
xcrun lipo -create "${bins[@]}" -output "$app/Contents/MacOS/Unmoor"
ditto .deps/sparkle/Sparkle.framework "$app/Contents/Frameworks/Sparkle.framework"
cp Resources/Unmoor.icns "$app/Contents/Resources/"
cp .deps/sparkle/LICENSE "$app/Contents/Resources/Sparkle-LICENSE.txt"
python3 - "$app" "$version" "$build" "$deployment" <<'PYTHON'
import base64
import os
import plistlib
import sys

app, version, build, minimum = sys.argv[1:]
with open('Config/Info.plist', 'rb') as source:
    info = plistlib.load(source)
if len(base64.b64decode(info['SUPublicEDKey'], validate=True)) != 32 or not info['SUFeedURL'].startswith('https://'):
    raise SystemExit('Invalid Sparkle release configuration.')
info.update(CFBundleShortVersionString=version, CFBundleVersion=build, LSMinimumSystemVersion=minimum)
info['UnmoorPreRelease'] = os.getenv('UNMOOR_CHANNEL', 'beta') == 'beta'
if os.getenv('UNMOOR_SOURCE_COMMIT'):
    info['UnmoorSourceCommit'] = os.environ['UNMOOR_SOURCE_COMMIT']
with open(app + '/Contents/Info.plist', 'wb') as result:
    plistlib.dump(info, result)
PYTHON
identity=${UNMOOR_SIGN_IDENTITY:--}
sign=(--force --sign "$identity")
if [[ "$identity" != "-" ]]; then sign+=(--options runtime --timestamp); fi
sparkle="$app/Contents/Frameworks/Sparkle.framework/Versions/Current"
for item in "$sparkle"/XPCServices/*.xpc "$sparkle/Updater.app" "$sparkle/Autoupdate" "$app/Contents/Frameworks/Sparkle.framework" "$app"; do
    if [[ -e "$item" ]]; then codesign "${sign[@]}" "$item"; fi
done
for arch in "${arches[@]}"; do
    xcrun lipo "$app/Contents/MacOS/Unmoor" -verify_arch "$arch"
    xcrun lipo "$app/Contents/Frameworks/Sparkle.framework/Sparkle" -verify_arch "$arch"
done
codesign --verify --deep --strict "$app"
if [[ -e "$output/Unmoor.app" ]]; then mv "$output/Unmoor.app" "$stage/Previous.app"; fi
mv "$app" "$output/Unmoor.app"
printf '%s\n' "$output/Unmoor.app"
