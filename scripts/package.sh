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
cp 安装.command 键鼠开关.command LICENSE CONTRIBUTING.md README.en.md "$dest/"
# 二进制包不含源码，把源码相对链接替换为同一版本的 GitHub 链接。
sed -E "s#\]\((src/[^)]*|control/[^)]*)\)#](https://github.com/Rzmile/BTSwitch/blob/v$version/\1)#g" README.md > "$dest/README.md"
cp src/使用说明.txt "$dest/"
ditto -c -k --norsrc --keepParent "$dest" "dist/$name.zip"
(cd dist && shasum -a 256 "$name.zip" > "$name.zip.sha256")
echo "换机包 dist/$name.zip"
