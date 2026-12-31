#!/bin/bash
# 用本机 SDK 编译，输出至独立目录。不会启动应用或改变现有授权。
set -euo pipefail
cd "$(dirname "$0")"
if ! xcrun --find clang >/dev/null 2>&1; then
    echo '请先运行 xcode-select --install，安装完成后重试。' >&2
    exit 1
fi
mkdir -p build
out=$(mktemp -d "$PWD/build/artifacts.XXXXXXXX")
echo "构建目录 $out"
common=(-Wall -Werror -Wno-deprecated-declarations -fobjc-arc -fblocks -mmacosx-version-min=13.0 -framework Cocoa -framework ApplicationServices)
# 测试使用本机架构。菜单测试运行在独立的可执行文件中，不会打开 BT Remote。
for name in test testChord testGuard testMotion; do
    clang -Wall -Werror "src/$name.c" -o "$out/$name"
    "$out/$name"
done
for name in testWin testMenu; do
    clang "${common[@]}" "src/$name.m" -o "$out/$name"
    "$out/$name"
done
clang "${common[@]}" -DUNIT_TEST control/Switch.m -o "$out/testControl"
"$out/testControl"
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
    clang "${common[@]}" -arch arm64 -arch x86_64 -Oz -Wl,-dead_strip -Wl,-x "$src" -o "$app/Contents/MacOS/$exe"
    lipo "$app/Contents/MacOS/$exe" -verify_arch arm64 x86_64
    codesign --force --sign - --options runtime "$app"
    codesign --verify --strict "$app"
}
build_app BTSwitch src/BTSwitch.m src/Info.plist
build_app 键鼠开关 control/Switch.m control/Info.plist
echo "$out" > build/last-success
printf '构建通过。两款应用位于 %s\n' "$out"
