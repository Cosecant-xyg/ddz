#!/usr/bin/env bash
set -euo pipefail

repo_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
output_dir=${1:-"$repo_dir/release"}
if [[ -e "$output_dir" ]]; then
    printf '输出已存在：%s\n' "$output_dir" >&2
    exit 1
fi

work_dir=$(mktemp -d -p /tmp mfl-release.XXXXXX)
trap 'rm -rf -- "$work_dir"' EXIT
mkdir -p -- "$output_dir"

"$repo_dir/scripts/package-godot.sh" all "$work_dir/dist"
( cd "$work_dir/dist" && zip -qr "$work_dir/MFL-DDZ-windows-x86_64.zip" MFL-DDZ-windows-x86_64 )
cp -- "$work_dir/dist/MFL-DDZ-linux-x86_64.AppImage" "$output_dir/MFL-DDZ-linux-x86_64.AppImage"
cp -- "$work_dir/MFL-DDZ-windows-x86_64.zip" "$output_dir/MFL-DDZ-windows-x86_64.zip"
( cd "$work_dir/dist" && cp -- MFL-DDZ-android-arm64.apk "$output_dir/MFL-DDZ-android-arm64.apk" )
( cd "$output_dir" && sha256sum MFL-DDZ-linux-x86_64.AppImage MFL-DDZ-windows-x86_64.zip MFL-DDZ-android-arm64.apk > SHA256SUMS.txt )
printf '%s\n' "$output_dir/MFL-DDZ-linux-x86_64.AppImage" "$output_dir/MFL-DDZ-windows-x86_64.zip" "$output_dir/SHA256SUMS.txt"
