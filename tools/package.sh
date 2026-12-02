#!/usr/bin/env bash
# Builds dist/Hallow-<version>.zip with the same files a release ships.
#   tools/package.sh            build the zip
#   tools/package.sh --install  also copy the addon into the Mac's Forever AddOns folder
set -euo pipefail
cd "$(dirname "$0")/.."

version=$(git describe --tags --always --dirty 2>/dev/null || echo dev)
stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
mkdir "$stage/Hallow"
cp -R Hallow.toc Bindings.xml ./*.lua Media CHANGELOG.md "$stage/Hallow/"
perl -pi -e "s/\@project-version\@/$version/" "$stage/Hallow/Hallow.toc"
find "$stage" -name .DS_Store -delete

mkdir -p dist
zip_path="dist/Hallow-$version.zip"
rm -f "$zip_path"
(cd "$stage" && zip -qr - Hallow) > "$zip_path"
echo "built $zip_path"

if [[ "${1:-}" == "--install" ]]; then
    dest="/Applications/World of Warcraft/_forever_/Interface/AddOns/Hallow"
    mkdir -p "$dest"
    rsync -a --delete "$stage/Hallow/" "$dest/"
    echo "installed to $dest"
fi
