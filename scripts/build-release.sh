#!/bin/bash
# Builds the release archive: a universal, ad-hoc signed binary together with
# LICENSE and README.md. Prints the path of the archive.
#
# Usage: scripts/build-release.sh <version>    e.g. 1.2.3, without the leading "v"
set -euo pipefail

version="${1:-}"
if [[ ! "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
    echo "usage: $0 <version>    (N.N.N, without the leading v)" >&2
    exit 64
fi

# With CDPATH exported, cd may print the directory it picked or pick another one.
unset CDPATH
cd "$(dirname "$0")/.."

name=kbd-layout-switcher
version_file="Sources/$name/Version.swift"
build=(swift build -c release --arch arm64 --arch x86_64)

# The version is a constant in the source: SwiftPM can't inject a string at
# link time. The file is put back on exit, so a local run leaves the tree clean.
saved="$(mktemp)"
stage="$(mktemp -d)"
cp "$version_file" "$saved"
cleanup() {
    cp "$saved" "$version_file"
    rm -rf "$saved" "$stage"
}
trap cleanup EXIT

sed -i '' "s/^let version = .*/let version = \"$version\"/" "$version_file"
if ! grep -q "^let version = \"$version\"\$" "$version_file"; then
    echo "could not set the version in $version_file" >&2
    exit 1
fi

"${build[@]}" >&2
binary="$("${build[@]}" --show-bin-path)/$name"

archs="$(lipo -archs "$binary")"
for arch in arm64 x86_64; do
    if [[ " $archs " != *" $arch "* ]]; then
        echo "$binary lacks $arch (it has: $archs)" >&2
        exit 1
    fi
done

reported="$("$binary" version)"
if [[ "$reported" != "$version" ]]; then
    echo "$binary reports version $reported, expected $version" >&2
    exit 1
fi

# Ad-hoc: there is no Developer ID behind this project, and the binary is not
# notarized. The cask removes the quarantine attribute instead.
codesign --force --sign - "$binary" >&2
codesign --verify --strict "$binary"

cp "$binary" LICENSE README.md "$stage/"
mkdir -p dist
archive="dist/${name}_${version}_darwin_universal.tar.gz"
tar -czf "$archive" -C "$stage" "$name" LICENSE README.md

# Absolute: the script has changed directory, so a relative path would mean
# nothing to a caller that started somewhere else.
echo "$PWD/$archive"
