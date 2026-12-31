#!/bin/bash
# 新机首次安装。始终保留已有 App，不改蓝牙、权限、偏好设置或自启动项。
set -euo pipefail
cd "$(dirname "$0")"
dst=/Applications
if [[ -f ./build.sh && -f src/BTSwitch.m ]]; then
    bash ./build.sh
    src=$(cat build/last-success)
else
    src="$PWD"
fi
names=(BTSwitch.app 键鼠开关.app)
ids=(local.btswitch.mac local.btswitch.control)
for i in 0 1; do
    app="$src/${names[i]}"
    codesign --verify --strict "$app"
    actual=$(plutil -extract CFBundleIdentifier raw "$app/Contents/Info.plist")
    [[ "$actual" == "${ids[i]}" ]] || { echo "标识不匹配 $app"; exit 1; }
    if [[ -e "$dst/${names[i]}" || -L "$dst/${names[i]}" ]]; then
        echo "已有 $dst/${names[i]}，为避免覆盖，未安装任何应用。"
        exit 1
    fi
done
if [[ ! -w "$dst" ]]; then
    echo "请用访达把 $src 中的两款应用拖到应用程序文件夹。"
    exit 1
fi
for name in "${names[@]}"; do
    # 原子创建新目录，避免与另一份安装程序合并写入。
    mkdir "$dst/$name"
    ditto "$src/$name" "$dst/$name"
    codesign --verify --strict "$dst/$name"
done
echo '已安装 BTSwitch 和键鼠开关。请先打开商店版 BT Remote，配对并将目标命名为 Windows。'
