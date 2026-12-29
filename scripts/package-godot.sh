#!/usr/bin/env bash
set -euo pipefail

usage() {
    cat <<'HELP'
用法：scripts/package-godot.sh [all|windows|linux|android] [输出目录]

需要 Godot 4.8 或更新的 Godot 4 编辑器、与编辑器版本匹配的导出模板。
构建 Linux AppImage 还需要 appimagetool。默认输出至仓库的 dist/。

可选环境变量：
  GODOT_BIN           Godot 编辑器程序，默认 godot
  APPIMAGETOOL        AppImage 打包工具，默认 appimagetool
  APPIMAGE_RUNTIME    本地 x86_64 AppImage 运行时文件，可用于离线打包
  ANDROID_SDK_ROOT    Android SDK 根目录（默认使用现有环境）
  ANDROID_DEBUG_KEYSTORE  Android debug.keystore 路径，默认 $HOME/.android/debug.keystore
HELP
}

fail() {
    printf '%s\n' "$*" >&2
    exit 1
}

if [[ ${1:-} == --help || ${1:-} == -h ]]; then
    usage
    exit 0
fi
(( $# <= 2 )) || fail "参数过多。请运行 $0 --help。"
target=${1:-all}
case "$target" in
    all|windows|linux|android) ;;
    *) fail "未知目标：$target。请运行 $0 --help。" ;;
esac

repo_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
godot_bin=${GODOT_BIN:-godot}
appimagetool_bin=${APPIMAGETOOL:-appimagetool}
command -v "$godot_bin" >/dev/null || fail "找不到 Godot 编辑器：$godot_bin"
if [[ $target == linux || $target == all ]]; then
    [[ $(uname -s) == Linux ]] || fail "请在 Linux 上构建 AppImage。"
    command -v "$appimagetool_bin" >/dev/null || fail "找不到 appimagetool，请设置 APPIMAGETOOL。"
fi
if [[ $target == android || $target == all ]]; then
    android_keystore=${ANDROID_DEBUG_KEYSTORE:-"${HOME:-}/.android/debug.keystore"}
    [[ -s $android_keystore ]] || fail "找不到 Android debug keystore：$android_keystore"
    export GODOT_ANDROID_KEYSTORE_DEBUG_PATH="$android_keystore"
    export GODOT_ANDROID_KEYSTORE_DEBUG_USER=${GODOT_ANDROID_KEYSTORE_DEBUG_USER:-androiddebugkey}
    export GODOT_ANDROID_KEYSTORE_DEBUG_PASSWORD=${GODOT_ANDROID_KEYSTORE_DEBUG_PASSWORD:-android}
fi

output_dir=${2:-${MFL_PACKAGE_OUTPUT:-"$repo_dir/dist"}}
mkdir -p -- "$output_dir"
output_dir=$(cd -- "$output_dir" && pwd)
windows_name=MFL-DDZ-windows-x86_64
appimage_name=MFL-DDZ-linux-x86_64.AppImage
android_name=MFL-DDZ-android.apk
if [[ ($target == windows || $target == all) && ( -e $output_dir/$windows_name || -L $output_dir/$windows_name ) ]]; then
    fail "输出已存在：$output_dir/$windows_name。请使用新的输出目录。"
fi
if [[ ($target == linux || $target == all) && ( -e $output_dir/$appimage_name || -L $output_dir/$appimage_name ) ]]; then
    fail "输出已存在：$output_dir/$appimage_name。请使用新的输出目录。"
fi
if [[ $target == android && ( -e $output_dir/$android_name || -L $output_dir/$android_name ) ]]; then
    fail "输出已存在：$output_dir/$android_name。请使用新的输出目录。"
fi

stage_dir=$(mktemp -d -- "$output_dir/.mfl-package.XXXXXX")
appimage_workdir=
trap 'rm -rf -- "$stage_dir" ${appimage_workdir:+"$appimage_workdir"}' EXIT
project_dir="$repo_dir/godot"
"$godot_bin" --headless --path "$project_dir" --import

copy_notices() {
    cp -- "$repo_dir/NOTICE.md" "$1/NOTICE.md"
    cp -- "$repo_dir/docs/licenses/Godot.txt" "$1/Godot-LICENSE.txt"
}

if [[ $target == windows || $target == all ]]; then
    windows_dir="$stage_dir/$windows_name"
    mkdir -- "$windows_dir"
    "$godot_bin" --headless --path "$project_dir" --export-release "Windows x86_64" "$windows_dir/MFL-DDZ.exe"
    [[ -s $windows_dir/MFL-DDZ.exe && -s $windows_dir/MFL-DDZ.pck ]] ||
        fail "Windows 导出没有生成完整的 EXE 与 PCK。请确认已安装匹配的 Godot 导出模板。"
    copy_notices "$windows_dir"
fi

if [[ $target == linux || $target == all ]]; then
    appimage_workdir=$(mktemp -d -p /tmp mfl-appimage.XXXXXX)
    app_dir="$appimage_workdir/MFL-DDZ.AppDir"
    game_dir="$app_dir/usr/bin"
    mkdir -p -- "$game_dir"
    "$godot_bin" --headless --path "$project_dir" --export-release "Linux x86_64" "$game_dir/MFL-DDZ.x86_64"
    [[ -s $game_dir/MFL-DDZ.x86_64 && -s $game_dir/MFL-DDZ.pck ]] ||
        fail "Linux 导出没有生成完整的程序与 PCK。请确认已安装匹配的 Godot 导出模板。"
    chmod 755 -- "$game_dir/MFL-DDZ.x86_64"
    cat > "$app_dir/AppRun" <<'RUN'
#!/bin/sh
app_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
exec "$app_dir/usr/bin/MFL-DDZ.x86_64" "$@"
RUN
    chmod 755 -- "$app_dir/AppRun"
    cat > "$app_dir/mfl-ddz.desktop" <<'DESKTOP'
[Desktop Entry]
Type=Application
Name=MFL 斗地主
Exec=MFL-DDZ.x86_64
Icon=mfl-ddz
Terminal=false
Categories=Game;CardGame;
DESKTOP
    cp -- "$project_dir/art/king.png" "$app_dir/mfl-ddz.png"
    ln -s mfl-ddz.png "$app_dir/.DirIcon"
    copy_notices "$app_dir"
    appimage_args=(--no-appstream)
    if [[ -n ${APPIMAGE_RUNTIME:-} ]]; then
        [[ -s $APPIMAGE_RUNTIME ]] || fail "找不到 AppImage 运行时：$APPIMAGE_RUNTIME"
        # 部分 appimagetool 版本无法解析含中文的 runtime 绝对路径。
        cp -- "$APPIMAGE_RUNTIME" "$appimage_workdir/runtime"
        appimage_args+=(--runtime-file "$appimage_workdir/runtime")
    fi
    ARCH=x86_64 APPIMAGE_EXTRACT_AND_RUN=1 "$appimagetool_bin" "${appimage_args[@]}" \
        "$app_dir" "$stage_dir/$appimage_name"
    [[ -s $stage_dir/$appimage_name ]] || fail "未生成 AppImage。"
    chmod 755 -- "$stage_dir/$appimage_name"
fi

if [[ $target == android || $target == all ]]; then
    android_path="$stage_dir/$android_name"
    "$godot_bin" --headless --path "$project_dir" --export-debug "Android Universal" "$android_path"
    [[ -s $android_path ]] || fail "Android 导出没有生成 APK。请确认 Android export templates、SDK 和 debug keystore 已配置。"
fi

if [[ $target == windows || $target == all ]]; then
    mv -T -- "$stage_dir/$windows_name" "$output_dir/$windows_name"
    printf '%s\n' "$output_dir/$windows_name"
fi
if [[ $target == linux || $target == all ]]; then
    mv -T -- "$stage_dir/$appimage_name" "$output_dir/$appimage_name"
    printf '%s\n' "$output_dir/$appimage_name"
fi
if [[ $target == android || $target == all ]]; then
    mv -T -- "$stage_dir/$android_name" "$output_dir/$android_name"
    printf '%s\n' "$output_dir/$android_name"
fi
