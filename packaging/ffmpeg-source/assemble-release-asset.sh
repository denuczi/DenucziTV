#!/usr/bin/env bash
# Assemble the FFmpeg corresponding-source archive for the DenucziTV release.
# This script only writes local files; it never uploads or publishes anything.
set -euo pipefail

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repo_root="$(cd "$script_dir/../.." && pwd)"
version="${1:-$(sed -n 's/^version: \([0-9][0-9.]*\)+[0-9][0-9]*$/\1/p' "$repo_root/pubspec.yaml" | head -1)}"

if [[ -z "$version" ]]; then
    echo "Could not determine the application version from pubspec.yaml." >&2
    exit 1
fi

if [[ ! -f "$script_dir/SHA256SUMS" ]]; then
    echo "Missing $script_dir/SHA256SUMS; regenerate the source bundle hashes first." >&2
    exit 1
fi

output_dir="${2:-$repo_root/dist}"
asset="DenucziTV-$version-ffmpeg-source.tar.xz"
mkdir -p "$output_dir"

tar \
    --sort=name \
    --mtime='UTC 2026-12-01' \
    --owner=0 \
    --group=0 \
    --numeric-owner \
    -C "$repo_root/packaging" \
    -cJf "$output_dir/$asset" \
    ffmpeg-source

(
    cd "$output_dir"
    sha256sum "$asset" > "$asset.sha256"
)

echo "Created: $output_dir/$asset"
echo "Created: $output_dir/$asset.sha256"
echo "Upload both files to the v$version GitHub Release only after QA and release approval."
