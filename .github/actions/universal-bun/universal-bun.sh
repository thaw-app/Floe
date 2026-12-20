#!/usr/bin/env bash
# Makes the Bun a release embeds: Bun's Apple silicon and Intel builds in one file, so Floe's extensions run on both.
#
# Usage:
#   .github/actions/universal-bun/universal-bun.sh <output>
#
# Each download is checked against the SHA-256 pinned below before it is used. lipo keeps each half's own signature,
# Bun's Developer ID with the hardened runtime and the JIT entitlement, so nothing is signed again here.
set -euo pipefail

# Bump all three together, and the bun-version the workflows install for their own steps.
VERSION="1.5.0"
SHA256_AARCH64="f194c2c97c18cf3b1e55b5be86bcc6f31d8fb614e196da266986df44027e6e67"
SHA256_X64="02fc11bf84ae4fc0ff8b63e744f4e25599a277109e144f65b0e2f491bc9e29d5"

OUTPUT="${1:?usage: universal-bun.sh <output>}"

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

for arch in aarch64 x64; do
    archive="$work/bun-darwin-$arch.zip"
    curl --fail --silent --show-error --location --proto '=https' --tlsv1.2 \
        "https://github.com/oven-sh/bun/releases/download/bun-v${VERSION}/bun-darwin-${arch}.zip" -o "$archive"
    expected="SHA256_$(tr '[:lower:]' '[:upper:]' <<<"$arch")"
    echo "${!expected}  $archive" | shasum -a 256 -c - >/dev/null
    ditto -x -k "$archive" "$work"
done

mkdir -p "$(dirname "$OUTPUT")"
lipo -create "$work/bun-darwin-aarch64/bun" "$work/bun-darwin-x64/bun" -output "$OUTPUT"
codesign --verify --strict "$OUTPUT"
echo "$OUTPUT: Bun $("$OUTPUT" --version), $(lipo -archs "$OUTPUT")"
