#!/usr/bin/env bash
# CI 与发布共用同一套 AppImage 打包和验收步骤。
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
case "${1:-release}" in
  release) options=() ;;
  debug) options=(--debug --config '{"bundle":{"createUpdaterArtifacts":false}}') ;;
  *) echo "用法: $0 [debug|release]" >&2; exit 2 ;;
esac

# Tauri 2.11.5 首次下载 AppRun 时设置 0770，linuxdeploy 会将它原样移到
# AppRun.wrapped。预置同一份启动器，只改独立缓存，避免改动签名后的镜像。
work="$(mktemp -d /tmp/shellsmith-appimage.XXXXXXXX)"
trap 'rm -rf -- "$work"' EXIT
export XDG_CACHE_HOME="$work/cache"
launcher="$XDG_CACHE_HOME/tauri/AppRun-x86_64"
mkdir -p "$XDG_CACHE_HOME/tauri"
curl -fsSL --retry 3 -o "$launcher" \
  https://github.com/tauri-apps/binary-releases/releases/download/apprun-old/AppRun-x86_64
echo "f30140a43a0a59e46db21bdefdf749b9e9f2c6946e92afabbacf98b8ae73fb4f  $launcher" | sha256sum -c -
chmod 0755 "$launcher"

cd "$root/apps/shield-gui"
cargo tauri build --bundles appimage,deb "${options[@]}"

# 直接读成品的权限。只检查当前用户能否执行，会漏掉 root 所有的 0770。
images=("$root/target/${1:-release}/bundle/appimage/"*.AppImage)
[[ ${#images[@]} == 1 && -f "${images[0]}" ]] || { echo "预期生成一个 AppImage" >&2; exit 1; }
entries=(AppRun AppRun.wrapped usr/bin/mocika-shield)
offset="$("${images[0]}" --appimage-offset)"
unsquashfs -no-progress -o "$offset" -d "$work/image" "${images[0]}" "${entries[@]}"
for entry in "${entries[@]}"; do
  mode="$(stat -Lc '%a' "$work/image/$entry")"
  echo "$entry 权限 $mode"
  [[ "$mode" == 755 ]] || { echo "AppImage 启动文件权限异常" >&2; exit 1; }
done
