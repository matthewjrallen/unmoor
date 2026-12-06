#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
version=$(awk '$1 == "MARKETING_VERSION" {print $3}' Config/Release.xcconfig)
output="$PWD/dist/Unmoor-$version"
mkdir -p "$output"
app=$(scripts/build.sh | tail -1)
stage=$(mktemp -d "$output/.package.XXXXXX")
trap 'rm -rf "$stage"' EXIT
identity=${UNMOOR_SIGN_IDENTITY:--}
if [[ "$identity" != "-" ]]; then
    : "${UNMOOR_NOTARY_PROFILE:?Set UNMOOR_NOTARY_PROFILE for Developer ID distribution.}"
    ditto -c -k --sequesterRsrc --keepParent "$app" "$stage/notary.zip"
    xcrun notarytool submit "$stage/notary.zip" --keychain-profile "$UNMOOR_NOTARY_PROFILE" --wait
    xcrun stapler staple "$app"
    xcrun stapler validate "$app"
fi
if [[ ! -f .deps/dmgbuild/dmgbuild/__init__.py ]]; then
    python3 -m pip install --disable-pip-version-check --target .deps/dmgbuild \
        'dmgbuild==1.6.5' 'ds-store==1.3.1' 'mac-alias==2.2.2'
fi
PYTHONPATH="$PWD/.deps/dmgbuild" python3 -m dmgbuild -s Config/dmg-settings.py -D "app=$app" \
    "Unmoor" "$stage/Unmoor-$version.dmg"
if [[ "$identity" != "-" ]]; then
    codesign --sign "$identity" --timestamp "$stage/Unmoor-$version.dmg"
    xcrun notarytool submit "$stage/Unmoor-$version.dmg" --keychain-profile "$UNMOOR_NOTARY_PROFILE" --wait
    xcrun stapler staple "$stage/Unmoor-$version.dmg"
    xcrun stapler validate "$stage/Unmoor-$version.dmg"
fi
hdiutil verify "$stage/Unmoor-$version.dmg"
ditto -c -k --sequesterRsrc --keepParent "$app" "$stage/Unmoor-$version.zip"
ditto "$app" "$stage/Unmoor.app"
for asset in "Unmoor-$version.dmg" "Unmoor-$version.zip"; do mv "$stage/$asset" "$output/$asset"; done
if [[ -d "$output/Unmoor.app" ]]; then mv "$output/Unmoor.app" "$stage/Old.app"; fi
mv "$stage/Unmoor.app" "$output/Unmoor.app"
printf '%s\n' "$output"
