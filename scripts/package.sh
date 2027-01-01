#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
bash build.sh
out=$(cat build/last-success)
version=$(plutil -extract CFBundleShortVersionString raw src/Info.plist)
name="BTSwitch-$version"
mac="$name-macOS"
win="$name-Windows-x64"
mkdir -p dist
stage=$(mktemp -d "$PWD/build/.package.XXXXXXXX")
trap 'rm -rf -- "$stage"' EXIT
trap 'exit 1' HUP INT TERM
mkdir "$stage/$mac" "$stage/$win"
for app in "BTSwitch.app" 键鼠开关.app; do
    ditto "$out/$app" "$stage/$mac/$app"
done
cp 安装.command 键鼠开关.command "$stage/$mac/"
cp "$out/BTSwitch-Windows.exe" "$stage/$win/"
for package in "$mac" "$win"; do
    cp README.en.md LICENSE NOTICE.md CONTRIBUTING.md "$stage/$package/"
    mkdir "$stage/$package/docs"
    cp docs/text-clipboard.md "$stage/$package/docs/"
    guide="使用说明.txt"
    if [[ "$package" == "$win" ]]; then guide="Start-Here.txt"; fi
    cp src/使用说明.txt "$stage/$package/$guide"
    sed -E "s#\]\(src/使用说明.txt\)#]($guide)#g; s#\]\(((src|control|bridge)/[^)]*)\)#]#g" README.md > "$stage/$package/README.md"
done
ditto -c -k --norsrc --keepParent "$stage/$mac" "$stage/$mac.zip"
(
    cd "$stage"
    /usr/bin/zip -q -r "$win.zip" "$win"
    shasum -a 256 "$mac.zip" "$win.zip" > "$name-SHA256.txt"
)
mv -f "$stage/$mac.zip" "$stage/$win.zip" "$stage/$name-SHA256.txt" dist/
