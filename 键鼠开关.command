#!/bin/zsh
# 双击切换，也可以从终端传入 on、off 或 status。
set -eu
controller='/Applications/键鼠开关.app/Contents/MacOS/BTControl'
if [[ ! -x "$controller" ]]; then
  print -u2 '请确认“键鼠开关.app”在应用程序文件夹内。'
  exit 1
fi
exec "$controller" "${1:-toggle}"
