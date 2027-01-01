# BTSwitch

**BTSwitch 1.11.0 Beta 1** 支持[蓝牙剪贴板](#可选的蓝牙剪贴板)。两端都升级后，切换键鼠会自动同步新复制的文字或单张图片。已有配对可以沿用。

[下载 macOS 通用版](https://github.com/Rzmile/BTSwitch/releases/download/v1.11.0-beta.1/BTSwitch-1.11.0-macOS.zip) · [下载 Windows x64 免安装版](https://github.com/Rzmile/BTSwitch/releases/download/v1.11.0-beta.1/BTSwitch-1.11.0-Windows-x64.zip) · [SHA-256 校验值](https://github.com/Rzmile/BTSwitch/releases/download/v1.11.0-beta.1/BTSwitch-1.11.0-SHA256.txt)

当前下载为 Beta 1。主分支源码另含重连期间的图片同步修复和大图内存优化。

[历史版本](https://github.com/Rzmile/BTSwitch/releases) · [English](README.en.md) · [反馈问题](https://github.com/Rzmile/BTSwitch/issues)

A macOS menu bar companion for BT Remote. Press **Control + Option** to switch your Mac keyboard and pointer between macOS and Windows over Bluetooth.

用 Mac 的键盘、鼠标和触控板控制 Windows。短按 **⌃ Control + ⌥ Option**，松开两键后切换，再按一次返回 Mac。两台电脑可以各自连接 Wi-Fi，无需开热点。

这是独立的非官方辅助工具，通过 macOS 辅助功能操作 [BT Remote](https://github.com/jqssun/darwin-bt-remote) 的 Direct Input 开关。BT Remote 负责蓝牙传输，需单独安装。BTSwitch 不修改它的程序文件。

| 组件 | 用途 |
| --- | --- |
| BTSwitch 1.11.0 | 菜单栏快捷键、无窗口切换、接收端检查和鼠标位移合并 |
| 键鼠开关 1.1 | 一键启动或完全退出两个程序 |
| [BT Remote（App Store）](https://apps.apple.com/app/id6778921831) | 另行安装。通过蓝牙 HID 向目标设备发送输入，只用键鼠时 Windows 不需要伴侣应用 |

## 第一次使用

> 两款辅助应用使用本地签名，未经过 Apple 公证。请从本仓库下载。也可以[从源码构建](#从源码重建)。应用会使用权限操作其他程序和处理鼠标输入，授权前请核实来源。

1. **安装依赖**。下载商店版 BT Remote，确认应用在 `/Applications/BTRemote.app`。这份代码配合 0.0.4 的英文界面开发。若界面名称或布局变化，先确认 Setup 和 Direct Input 仍可用。
2. **安装工具**。解压 `BTSwitch-1.11.0-macOS.zip`。已有旧版时，先切回 Mac 并退出旧版。可先在独立的解压目录打开新版 BTSwitch.app 试用。新机安装时，把 BTSwitch 和「键鼠开关」拖到「应用程序」，或双击包内的 `安装.command`，两种方法选一种。安装脚本遇到同名应用会停下。请勿从压缩包里直接运行应用。
3. **配对**。先打开 BT Remote，允许蓝牙及所需的辅助功能，在 Setup 选 Low Energy，按需点 Start Advertising。在 Windows 的「设置 → 蓝牙和设备 → 添加设备 → 蓝牙」中选择这台 Mac 对应的设备。如有配对码，请核对一致再确认。
4. **确认接收端**。在 BT Remote 的 Setup 中通过设备信息按钮把已核实的目标别名改成 **`Windows`**（区分大小写），仅勾选它。保持 Direct Input 关闭，停留在 Setup。不要根据列表顺序猜测 [Unknown] 的身份。
5. **首次授权**。打开 BTSwitch，在 macOS「隐私与安全性」按提示授权操作 BT Remote。要使用鼠标合并，点菜单栏「检查鼠标合并权限」。部分系统将相关选项列在「系统与 App 保护覆盖」。权限可能允许控制整台 Mac 和访问其他应用数据，只给已核实的程序授权。若不授权鼠标合并，将保留原速。
6. **验收**。看到 ⇄ 后按下并松开 ⌃⌥，等菜单栏显示 Win，再在 Windows 空白记事本用无敏感内容试打、移动、滚动。再次按 ⌃⌥，确认 Mac 恢复控制。

换机要重新配对、核对设备和授权。仓库不保存系统授权、蓝牙密钥、配对记录、账户数据或快捷指令数据库。剪贴板需单独验证并启用。

## 可选的蓝牙剪贴板

首次同意前不传剪贴板内容。只用键鼠时，继续按原方式使用，Windows 不需要运行额外程序。若要让新复制的文字或图片随切换一起过去，请使用配套的 Windows x64 便携接收端，无需管理员权限或安装运行库。

1. **配对电脑**。保留原来的 BT Remote 键鼠配对，再确认 Mac 和 Windows 在系统蓝牙中已配对，并能建立经典蓝牙 RFCOMM 连接。低功耗键鼠能用不代表文字通道可用。
2. **启动两端**。Windows 10/11 x64 先关闭旧窗口，解压 `BTSwitch-1.11.0-Windows-x64.zip` 并运行 `BTSwitch-Windows.exe`，然后打开 Mac 版。Windows 接收端未签名。保留原有配对记录即可自动连接。窗口可最小化，M 回车显示内存。
3. **首次连接**。Mac 会在系统已配对的电脑里查找接收端。发现唯一一台后，核对两端提示并同意，无需抄通道和配对码。若未发现，点“自动查找 Windows 接收端”。多台候选、系统未发布服务或只有一端保留旧记录时，用“备用 · 手动配对剪贴板…”并在 Windows 输入 P 回车查看备用码。请勿分享配对码或截图。
4. **查看连接**。看到“已连接 · 切换时同步文字和图片”后再复制。菜单中的“测试文字连接（不传内容）”检查当前链路，“最近同步”显示两个方向最近一次成功的耗时。中断后自动重试，超过次数后在下次切换或点测试时重连。只验证连接时不会读取文字。

| 方向 | 复制 | 切换 | 粘贴 |
| --- | --- | --- | --- |
| Mac → Windows | ⌘C | 短按并松开 ⌃⌥，等 Win✓ | Ctrl+V |
| Windows → Mac | 先切到 Windows，等 Win… 消失后 Ctrl+C | 短按并松开 ⌃⌥，等 ⇄✓ | ⌘V |

只发送切换前最后一次新复制的内容。文字支持中文、网址、表情和多行代码。每次最多 64 KiB（UTF-8）。文件和识别到的保密内容会跳过。没有新内容就保留对端剪贴板。**…** 表示连接中，**✓** 表示有新内容就绪，**–** 表示跳过，**!** 表示同步失败。请等 ✓ 再粘贴，提前粘贴可能得到旧内容。

图片请用截图工具或应用里的“复制图像”，直接复制文件会跳过。优先保留小图为 PNG，照片或复杂大图可能转成最长边 1920 像素的 JPEG。单张编码后上限 2 MiB，过大或不支持的图片可能跳过。动画只取首帧。传输时看菜单栏百分比，等 ✓ 再粘贴。快速切回可能取消传输。点“图片测速（不改剪贴板）”可用合成图验证蓝牙往返，结果不含复制或粘贴耗时。

隐私方面，未标记的密码、令牌或验证码仍可能发送。处理敏感内容前请在 Mac 菜单暂停剪贴板同步。恢复后重新复制，暂停期间的内容不会补发。选择“关闭剪贴板同步并忘记配对”可只保留键鼠功能。

文字和图片通过经典蓝牙和双向认证的 TLS 1.3 传输，无需校园网互通、热点或云服务器。Mac 把配对配置放在钥匙串中，Windows 使用当前用户的 DPAPI。应用不记录文字历史、不向网盘写入剪贴板内容。1.11.0 两端复用同一条加密连接，Mac 保持一个文字助手，暂停或退出时断开。首次自动配对在系统已认证并加密的蓝牙通道上经确认生成全新凭据，已保存的密钥不会下发。Windows 窗口等待蓝牙连接，不做剪贴板轮询，日常同步只刷新一行状态。其他剪贴板软件仍可能读取系统中的文字。

一组配对电脑用 169 KB 合成图实测，单向传输约需 5～6 秒。测速只验证数据往返，不包含图片编码和粘贴。不同蓝牙适配器的表现可能不同。参见[实机记录与仿真测试](docs/text-clipboard.md)。

## 日常操作

- 日常切换用 ⌃⌥。首次启动后，菜单栏的 … 表示正在等设备，⇄ 表示在 Mac 侧，Win 表示转发中。看到 **Win ?** 请暂停输入敏感信息，先检查 Direct Input 和设备勾选。
- 想完全停止时先切回 Mac，再点「键鼠开关」。若两个应用都已开启，它会正常退出两者。否则会启动未运行的应用。完全退出会断开蓝牙连接，部分 Windows 设备再次连接时需要重新配对。
- 还原控制中心按钮时，在「快捷指令」中新建「键鼠开关」，添加「打开 App」动作并选择「键鼠开关.app」。如系统支持，在控制中心编辑控件，添加指向该快捷指令的控件。也可直接使用应用或双击 `键鼠开关.command`。
- 在 Mac 侧点 **⇄ → Windows 鼠标频率**，可选 125、167（默认）、200、250 Hz 或不限频。下次切入 Windows 生效。167 Hz 约每 6 ms 合并一次移动。它只改变转发时的目标间隔，不修改硬件回报率，也不保证 Windows 实收频率。停手有拖尾时先试 125 Hz。

- **松键后补发键盘状态** 默认开启，仅在 Windows 转发期间生效。复用已有的 150 ms 检查，按系统松键计数和修饰键状态请求 BT Remote 刷新当前按键，停止输入后最多重试两次。不读取具体键码，不模拟文字，不按超时清空正在长按的键。可在 ⇄ 菜单关闭，下次切换生效。

## 常见问题

| 现象 | 检查项 |
| --- | --- |
| Windows 松键后仍连打 | 确认已开启松键补发，必要时改用 125 Hz。仍在连打时先按 ⌃⌥ 退出转发。补发依赖 BT Remote 已收到 Mac 的松键及系统允许事件发送，无法修复断链或捕获层漏掉的松键。 |
| Win ? 或不切换 | 确认 Setup 已打开、没有弹窗、唯一的 Windows 已订阅并勾选。恢复时先用本机设备关闭 Direct Input。 |
| 更换程序后失效 | 本地签名可能变化。核实应用来源，再在系统设置中移除失效的 BTSwitch 授权，重新添加应用程序目录中的新版。 |
| Windows 搜不到 | 先看已有配对、蓝牙广播和连接状态。确认旧配对失效后再移除相应设备并重新配对，重新核对别名。 |
| Ctrl + 滚轮无法缩放网页 | 检查 Mac 辅助功能的「使用滚动手势配合修饰键来缩放」，若冲突可自行改键。 |
| 切换时出现设置窗口 | 默认开启「无窗口切换」，焦点获取失败时会进入兼容模式。详见使用说明。 |

## 从源码重建

两个自制应用的编译目标是 macOS 13 及以上，包含 arm64 与 x86_64。BT Remote 的系统要求以商店为准。程序采用本地临时签名，未做 Apple 公证。若系统阻止打开下载的应用，请核验来源、阅读代码并在新 Mac 上自行构建，无需关闭系统安全保护。

源码构建还需要 Go 1.24 或更高版本。接收端和 Mac 助手均无第三方 Go 模块依赖。运行已打包程序无需安装 Go。在本仓库源码根目录执行以下命令。缺少开发工具时先运行 `xcode-select --install`，等待安装完成。

```bash
bash 安装.command     # 运行测试、编译并安装，不覆盖已有应用
```

只想检查源码时运行 `bash build.sh`，输出位置记录在 `build/last-success`。运行 `bash scripts/package.sh` 生成 Mac 通用包、Windows x64 便携包和 SHA-256 清单。测试需要已登录的 Mac 图形会话，覆盖切换条件、鼠标事件、档位记忆、开关启停与失败回滚。测试不连接真实 Windows，配对和实际延迟需在目标设备上确认。

## 反馈和贡献

[提建议或报错](https://github.com/Rzmile/BTSwitch/issues/new/choose)可以直接写中文。想自己修改时，请先 Fork，再向 `main` 提交 Pull Request，由维护者审阅合并。详见[贡献指南](CONTRIBUTING.md)。反馈问题时请附 macOS、Windows、BT Remote 与 BTSwitch 版本，以及复现步骤、菜单栏状态和预期表现。请勿上传配对码、设备标识、私人窗口截图或输入内容。修改后请执行 `bash build.sh`，并说明是否实测了双向切换。

## 维护提示

- [ClipboardBridge.h](src/ClipboardBridge.h) 处理切换、暂停和 Mac 剪贴板。[wire.go](bridge/wire.go) 处理会话与文字协议，[imagewire.go](bridge/imagewire.go) 处理图片传输与测速。

- [BTSwitch.m](src/BTSwitch.m) 负责读辅助功能树、校验接收端、切换焦点和处理退出。上游更新后可先检查这里的控件标签。
- [Rules.h](src/Rules.h)、[Chord.h](src/Chord.h)、[Guard.h](src/Guard.h) 分别处理目标判断、修饰键序列及转发保护。设备别名只是筛选条件，不能证明设备身份。
- [Motion.h](src/Motion.h) 计算目标间隔和位移。[WinMotion.h](src/WinMotion.h) 在转发期间安装事件监听，结束时撤销。按钮与滚轮不降频。
- [Switch.m](control/Switch.m) 负责进程启停。命令行可用 `./键鼠开关.command status` 查看状态，或传入 `on`、`off`。
- [使用说明](src/使用说明.txt) 包含切换细节。两款自制工具不使用 IP 网络、不记录剪贴板文字。第三方 [BT Remote](https://github.com/jqssun/darwin-bt-remote) 独立安装，本项目未分发其代码或二进制。

## 开源许可

BTSwitch 和键鼠开关采用 [MIT 许可证](LICENSE)。欢迎复用和修改，请保留版权及许可声明。独立安装的 [BT Remote](https://github.com/jqssun/darwin-bt-remote) 由其上游项目单独授权，本仓库的 MIT 许可不覆盖该应用。
