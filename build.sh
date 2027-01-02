#!/bin/bash
# 保留最近一次通过验证的构建。不会启动应用或改变现有授权。
set -euo pipefail
cd "$(dirname "$0")"
if ! xcrun --find clang >/dev/null 2>&1; then
    echo '请先运行 xcode-select --install，安装完成后重试。' >&2
    exit 1
fi
if ! command -v go >/dev/null; then
    echo '从源码构建文字剪贴板需要 Go 1.24 或更高版本。使用已打包的应用无需 Go。' >&2
    exit 1
fi
mkdir -p build
current="$PWD/build/current"
stage="$PWD/build/.compiling"
if [[ -L build || -L "$current" || ( -e "$current" && ! -f "$current/.btswitch-generated" ) ]]; then
    echo '构建目录指向其他位置或包含未知内容，已保留原文件。' >&2
    exit 1
fi
if ! mkdir "$stage"; then
    echo '构建目录正被占用。请检查是否已有编译任务。' >&2
    exit 1
fi
cleanup_build() {
    if [[ -d "$stage/previous" && ! -e "$current" ]]; then
        mv "$stage/previous" "$current" || return 1
    fi
    rm -rf -- "$stage"
}
trap cleanup_build EXIT
trap 'exit 1' HUP INT TERM
out="$stage/new"
mkdir "$out"
common=(-Wall -Werror -Wno-deprecated-declarations -fobjc-arc -fblocks -mmacosx-version-min=13.0 -framework ImageIO -framework Cocoa -framework CoreAudio -framework ApplicationServices -framework IOBluetooth -framework Security)
# 测试使用本机架构。菜单测试运行在独立的可执行文件中，不会打开 BT Remote。
for name in test testChord testGuard testMotion; do
    clang -Wall -Werror "src/$name.c" -o "$stage/$name"
    "$stage/$name"
done
for name in testWin testMenu testAudio testClipboard; do
    clang "${common[@]}" "src/$name.m" -o "$stage/$name"
    "$stage/$name"
done
clang "${common[@]}" -DUNIT_TEST control/Switch.m -o "$stage/testControl"
"$stage/testControl"
# Both signed helper and Windows binary are standalone, no Go needed at runtime.
(
    cd bridge
    go test ./...
    go vet ./...
    GOOS=windows GOARCH=amd64 go vet ./...
    GOOS=windows GOARCH=amd64 go build -trimpath -buildvcs=false -ldflags="-s -w" -o "$out/BTSwitch-Windows.exe" .
    for arch in arm64 amd64; do
        CGO_ENABLED=1 GOARCH="$arch" CGO_CFLAGS="-O2 -g -mmacosx-version-min=13.0" CGO_LDFLAGS="-mmacosx-version-min=13.0" MACOSX_DEPLOYMENT_TARGET=13.0 go build -trimpath -buildvcs=false -ldflags="-s -w" -o "$stage/TextBridge-$arch" .
    done
)
# 直接用本项目已生成的图标。只有重新设计图标时才需要编译 icon.m。
build_app() {
    local app="$out/$1.app" src="$2" plist="$3" exe
    plutil -lint "$plist"
    exe=$(plutil -extract CFBundleExecutable raw "$plist")
    mkdir -p "$app/Contents/MacOS"
    cp "$plist" "$app/Contents/Info.plist"
    if [[ "$exe" == BTControl ]]; then
        mkdir "$app/Contents/Resources"
        cp control/Key.icns "$app/Contents/Resources/"
    fi
    if [[ "$exe" == BTSwitch ]]; then
        mkdir -p "$app/Contents/Helpers"
        lipo -create "$stage"/TextBridge-{arm64,amd64} -output "$app/Contents/Helpers/TextBridge"
        codesign --force --sign - --options runtime "$app/Contents/Helpers/TextBridge"
    fi
    clang "${common[@]}" -arch arm64 -arch x86_64 -Oz -Wl,-dead_strip -Wl,-x "$src" -o "$app/Contents/MacOS/$exe"
    lipo "$app/Contents/MacOS/$exe" -verify_arch arm64 x86_64
    codesign --force --sign - --options runtime "$app"
    codesign --verify --strict "$app"
}
build_app "BTSwitch" src/BTSwitch.m src/Info.plist
build_app 键鼠开关 control/Switch.m control/Info.plist
touch "$out/.btswitch-generated"
printf '%s\n' "$current" > "$stage/last-success"
if [[ -d "$current" ]]; then mv "$current" "$stage/previous"; fi
mv "$out" "$current"
mv -f "$stage/last-success" build/last-success
printf '构建通过。两款应用位于 %s\n' "$current"
