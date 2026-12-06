#!/bin/bash
set -euo pipefail
umask 022
cd "$(dirname "$0")/.."
root=$PWD
die() { printf '%s\n' "$*" >&2; exit 1; }
version=$(awk '$1 == "MARKETING_VERSION" {print $3}' Config/Release.xcconfig)
build=$(awk '$1 == "CURRENT_PROJECT_VERSION" {print $3}' Config/Release.xcconfig)
minimum=$(awk '$1 == "MACOSX_DEPLOYMENT_TARGET" {print $3}' Config/Release.xcconfig)
tag="v$version"
repo=matthewjrallen/unmoor
channel=beta
publish=0
for arg in "$@"; do
    case "$arg" in
        --publish) publish=1 ;;
        --stable) channel='' ;;
        *) die "Usage: scripts/release.sh [--publish] [--stable]" ;;
    esac
done
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ && "$build" =~ ^[1-9][0-9]*$ ]] || die "Invalid release version or build."
export UNMOOR_CHANNEL="$channel"
export UNMOOR_ARCHS="arm64 x86_64"
[[ -z "$(git status --porcelain)" ]] || die "Commit all changes before preparing a release."
export UNMOOR_SOURCE_COMMIT=$(git rev-parse HEAD)
mkdir -p dist
lock="$root/dist/.release-lock"
mkdir "$lock" || die "Another release is running in this checkout."
stage=$(mktemp -d)
trap 'rm -rf "$stage"; rmdir "$lock"' EXIT
dmg="Unmoor-$version.dmg"
zip="Unmoor-$version.zip"
output="$root/dist/Unmoor-$version"
app="$output/Unmoor.app"
assets=("$dmg" "$zip" "$zip.eddsa" "SHA256SUMS.txt")
notes="$root/CHANGELOG.md"
awk -v version="$version" '/^## / { found = $2 == version; if (readable && !found) exit; if (found) readable=1; next } readable { print }' "$notes" > "$stage/notes.md"
[[ -s "$stage/notes.md" ]] || die "Add release notes under ## $version in CHANGELOG.md."
scripts/dependencies.sh
key=$(plutil -extract SUPublicEDKey raw Config/Info.plist)
feed=$(plutil -extract SUFeedURL raw Config/Info.plist)
https_only=(--proto '=https' --proto-redir '=https')
if [[ "$publish" == 1 ]]; then
    curl -sSL "${https_only[@]}" --max-time 20 -o /dev/null "$feed" \
        || die "The Sparkle feed URL must use HTTPS throughout the redirect chain."
fi
signer="$root/.deps/sparkle/bin/sign_update"
generator="$root/.deps/sparkle/bin/generate_appcast"
key_args=(--account unmoor)
if [[ -n "${UNMOOR_SPARKLE_PRIVATE_KEY:-}" ]]; then
    (umask 077; printf '%s\n' "$UNMOOR_SPARKLE_PRIVATE_KEY" > "$stage/sparkle-key")
    unset UNMOOR_SPARKLE_PRIVATE_KEY
    key_args=(--ed-key-file "$stage/sparkle-key")
else
    [[ "$("$root/.deps/sparkle/bin/generate_keys" --account unmoor -p)" == "$key" ]] || die "The dedicated Unmoor Keychain key is unavailable or does not match the pinned public key."
fi
scripts/test.sh
if [[ "$publish" == 1 ]]; then
    gh api user --jq .login >/dev/null || die "Authenticate GitHub CLI with content and Pages access."
    git ls-remote origin >/dev/null
    if gh release view "$tag" --repo "$repo" --json isDraft,isPrerelease,assets > "$stage/release-probe.json" 2>/dev/null; then
        mv "$stage/release-probe.json" "$stage/release.json"
        want=true; [[ "$channel" == beta ]] || want=false
        [[ "$(python3 -c 'import json,sys; print(str(json.load(open(sys.argv[1]))["isPrerelease"]).lower())' "$stage/release.json")" == "$want" ]] \
            || die "The existing release has a different channel. Published channels require explicit promotion."
        if [[ "$(python3 -c 'import json,sys; print(len(json.load(open(sys.argv[1]))["assets"]))' "$stage/release.json")" == 4 ]]; then
            mkdir -p "$stage/saved"
            gh release download "$tag" --repo "$repo" --dir "$stage/saved"
            (cd "$stage/saved" && shasum -a 256 -c SHA256SUMS.txt)
            ditto -x -k "$stage/saved/$zip" "$stage/saved"
            output="$stage/saved"
            app="$output/Unmoor.app"
        fi
    fi
fi
staged_source=$(plutil -extract UnmoorSourceCommit raw "$app/Contents/Info.plist" 2>/dev/null || true)
if [[ "$staged_source" != "$UNMOOR_SOURCE_COMMIT" || ! -f "$output/$zip" || ! -f "$output/$dmg" ]]; then
    [[ "$output" != "$stage/saved" ]] || die "A published asset does not match the tagged source."
    scripts/package.sh
fi
[[ "$(plutil -extract CFBundleVersion raw "$app/Contents/Info.plist")" == "$build" &&
   "$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")" == "$version" &&
   "$(plutil -extract SUPublicEDKey raw "$app/Contents/Info.plist")" == "$key" ]] || die "Staged bundle metadata is incorrect."
want_prerelease=true; [[ "$channel" == beta ]] || want_prerelease=false
[[ "$(plutil -extract UnmoorPreRelease raw "$app/Contents/Info.plist")" == "$want_prerelease" ]] || die "Staged app channel does not match. Move the old staging directory before rebuilding."
codesign --verify --deep --strict "$app"
for arch in arm64 x86_64; do
    xcrun lipo "$app/Contents/MacOS/Unmoor" -verify_arch "$arch"
done
signature=$("$signer" "${key_args[@]}" -p "$output/$zip")
mkdir -p "$root/.build/module-cache"
CLANG_MODULE_CACHE_PATH="$root/.build/module-cache" swift scripts/verify-update.swift "$key" "$output/$zip" "$signature"
printf '%s\n' "$signature" > "$output/$zip.eddsa"
(cd "$output" && shasum -a 256 "$dmg" "$zip" "$zip.eddsa" > SHA256SUMS.txt)

publish_dir="$stage/pages"
mkdir "$publish_dir"
if [[ "$publish" == 1 ]]; then
    git -C "$publish_dir" init -q -b gh-pages
    git -C "$publish_dir" remote add origin "$(git remote get-url origin)"
    git -C "$publish_dir" config credential.helper '!gh auth git-credential'
    if git ls-remote --exit-code origin refs/heads/gh-pages >/dev/null; then
        git -C "$publish_dir" fetch --depth=1 origin refs/heads/gh-pages
        git -C "$publish_dir" checkout -q -B gh-pages FETCH_HEAD
    fi
fi
feed_stage="$stage/feed"
mkdir "$feed_stage"
destination="$feed_stage/appcast.xml"
if [[ -f "$publish_dir/appcast.xml" ]]; then
    cp "$publish_dir/appcast.xml" "$stage/old.xml"
    cp "$stage/old.xml" "$destination"
fi
status=$(python3 - "$stage/old.xml" "$build" "$version" <<'PYTHON'
from pathlib import Path
import sys
from xml.etree import ElementTree as ET
path, build, version = sys.argv[1:]
ns = '{http://www.andymatuschak.org/xml-namespaces/sparkle}'
items = ET.parse(path).findall('./channel/item') if Path(path).exists() else []
releases = [(int(i.findtext(ns + 'version')), i.findtext(ns + 'shortVersionString')) for i in items]
if (int(build), version) in releases:
    print('existing')
elif any(old >= int(build) or tag == version for old, tag in releases):
    raise SystemExit('Sparkle build numbers must increase and marketing versions must be unique.')
else:
    print('new')
PYTHON
)
if [[ "$status" == new ]]; then
    cp "$output/$zip" "$feed_stage/"
    cp "$stage/notes.md" "$feed_stage/Unmoor-$version.md"
    channel_args=()
    if [[ -n "$channel" ]]; then channel_args=(--channel "$channel"); fi
    "$generator" "${key_args[@]}" ${channel_args[@]+"${channel_args[@]}"} --versions "$build" --maximum-versions 0 --maximum-deltas 0 \
        --link "${feed%appcast.xml}" --embed-release-notes \
        --download-url-prefix "https://github.com/$repo/releases/download/$tag/" "$feed_stage"
fi
"$signer" "${key_args[@]}" --verify "$destination"
detail=("$destination" "$stage/old.xml" "$tag" "$build" "$minimum" "$channel" "$output/$zip" "$signature")
UNMOOR_VERIFY_APPCAST_FLAGS=--offline python3 scripts/verify-appcast.py "${detail[@]}"
if [[ "$publish" != 1 ]]; then
    cp "$destination" "$output/appcast.xml"
    printf 'Prepared and verified local signed assets in %s\n' "$output"
    exit 0
fi

if git rev-parse --verify --quiet "refs/tags/$tag" >/dev/null; then
    [[ "$(git rev-parse "$tag^{}")" == "$UNMOOR_SOURCE_COMMIT" ]] || die "$tag already belongs to another commit."
else
    if git ls-remote --exit-code --tags origin "refs/tags/$tag" >/dev/null; then
        git fetch origin "refs/tags/$tag:refs/tags/$tag"
        [[ "$(git rev-parse "$tag^{}")" == "$UNMOOR_SOURCE_COMMIT" ]] || die "The remote tag belongs to another commit."
    else
        git tag -a "$tag" -m "Unmoor $version"
    fi
fi
git push --atomic origin HEAD:refs/heads/main "refs/tags/$tag:refs/tags/$tag"

if [[ ! -f "$stage/release.json" ]]; then
    prerelease=()
    if [[ "$channel" == beta ]]; then prerelease=(--prerelease); fi
    gh release create "$tag" --repo "$repo" --verify-tag --draft ${prerelease[@]+"${prerelease[@]}"} \
        --title "Unmoor $version" --notes-file "$stage/notes.md"
fi
is_draft=$(gh release view "$tag" --repo "$repo" --json isDraft --jq .isDraft)
mkdir "$stage/verified-downloads"
for asset in "${assets[@]}"; do
    if gh release download "$tag" --repo "$repo" --pattern "$asset" --dir "$stage/verified-downloads" 2>/dev/null; then
        cmp "$output/$asset" "$stage/verified-downloads/$asset" || die "Asset $asset exists with different bytes. Recover the original staging files."
    elif [[ "$is_draft" == true ]]; then
        gh release upload "$tag" --repo "$repo" "$output/$asset"
        gh release download "$tag" --repo "$repo" --pattern "$asset" --dir "$stage/verified-downloads"
        cmp "$output/$asset" "$stage/verified-downloads/$asset"
    else
        die "The published release is missing $asset."
    fi
done
if [[ "$is_draft" == true ]]; then gh release edit "$tag" --repo "$repo" --draft=false; fi
UNMOOR_VERIFY_APPCAST_FLAGS=--online python3 scripts/verify-appcast.py "${detail[@]}"
public="https://github.com/$repo/releases/download/$tag"
for asset in "${assets[@]}"; do
    curl -fsSL "${https_only[@]}" --range 0-0 --retry 2 --max-time 45 -o /dev/null "$public/$asset"
done
cp "$destination" "$publish_dir/appcast.xml"
cp Config/pages-index.html "$publish_dir/index.html"
touch "$publish_dir/.nojekyll"
git -C "$publish_dir" add appcast.xml index.html .nojekyll
if ! git -C "$publish_dir" diff --cached --quiet; then
    git -C "$publish_dir" -c user.name="$(git var GIT_AUTHOR_IDENT | sed 's/ <.*//')" \
        -c user.email="$(git var GIT_AUTHOR_IDENT | sed 's/^[^<]*<\([^>]*\)>.*/\1/')" \
        commit -qm "Publish Unmoor $version appcast"
    git -C "$publish_dir" push origin HEAD:refs/heads/gh-pages
fi
if ! gh api "repos/$repo/pages" > "$stage/pages.json" 2>/dev/null; then
    gh api "repos/$repo/pages" -X POST -f 'source[branch]=gh-pages' -f 'source[path]=/' >/dev/null 2>&1 \
        || gh api "repos/$repo/pages" > "$stage/pages.json" \
        || die "Configure GitHub Pages to deploy gh-pages from /(root), then rerun the release script."
fi
read -r branch path < <(gh api "repos/$repo/pages" --jq '.source | "\(.branch) \(.path)"')
[[ "$branch" == gh-pages && "$path" == / ]] || die "Configure GitHub Pages to deploy gh-pages from /(root), then rerun."
for ((attempt=0; attempt<45; attempt++)); do
    if curl -fsSL "${https_only[@]}" --max-time 20 "$feed" -o "$stage/deployed.xml" && cmp -s "$destination" "$stage/deployed.xml"; then
        "$signer" "${key_args[@]}" --verify "$stage/deployed.xml"
        printf 'Verified GitHub release %s and deployed signed appcast %s\n' "$tag" "$feed"
        exit 0
    fi
    sleep 8
done
die "GitHub Pages has not yet served the verified appcast. Check the Pages deployment and rerun."
