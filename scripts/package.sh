#!/bin/bash
# 只打包两款自制应用及换机材料。排除开发目录、签名凭据、用户偏好和设备数据。
set -euo pipefail
cd "$(dirname "$0")/.."
bash build.sh
out=$(cat build/last-success)
version=$(plutil -extract CFBundleShortVersionString raw src/Info.plist)
name="BTSwitch-$version-macOS"
dest="$out/$name"
mkdir -p dist "$dest"
for app in BTSwitch.app 键鼠开关.app; do
    ditto "$out/$app" "$dest/$app"
done
cp 安装.command 键鼠开关.command README.md "$dest/"
cp src/使用说明.txt "$dest/"
ditto -c -k --norsrc --keepParent "$dest" "dist/$name.zip"
(cd dist && shasum -a 256 "$name.zip" > "$name.zip.sha256")
echo "换机包 dist/$name.zip"
