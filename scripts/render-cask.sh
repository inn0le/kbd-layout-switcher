#!/bin/bash
# Prints the Homebrew cask for one release, from packaging/kbd-layout-switcher.rb.tmpl.
#
# Usage: scripts/render-cask.sh <version> <sha256 of the release archive>
set -euo pipefail

version="${1:-}"
sha256="${2:-}"
if [[ ! "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ || ! "$sha256" =~ ^[0-9a-f]{64}$ ]]; then
    echo "usage: $0 <version N.N.N> <sha256, 64 hex digits>" >&2
    exit 64
fi

# With CDPATH exported, cd may print the directory it picked, and that line
# would become the first line of the cask.
unset CDPATH
cd "$(dirname "$0")/.."

sed -e "s/@VERSION@/$version/g" -e "s/@SHA256@/$sha256/g" packaging/kbd-layout-switcher.rb.tmpl
