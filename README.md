# BTSwitch

[下载 macOS 版](https://github.com/Rzmile/BTSwitch/releases/latest) · [English](README.en.md) · [反馈问题](https://github.com/Rzmile/BTSwitch/issues)

A macOS menu bar companion for BT Remote. Press **Control + Option** to switch your Mac keyboard and pointer between macOS and Windows over Bluetooth.

用 Mac 的键盘、鼠标和触控板控制 Windows。短按 **⌃ Control + ⌥ Option**，松开两键后切换，再按一次返回 Mac。两台电脑可以各自连接 Wi-Fi，无需开热点。

这是独立的非官方辅助工具，通过 macOS 辅助功能操作 [BT Remote](https://github.com/jqssun/darwin-bt-remote) 的 Direct Input 开关。BT Remote 负责蓝牙传输，需单独安装。BTSwitch 不修改它的程序文件。

| 组件 | 用途 |
| --- | --- |
| BTSwitch 1.9.1 | 菜单栏快捷键、无窗口切换、接收端检查和鼠标位移合并 |
| 键鼠开关 1.1 | 一键启动或完全退出两个程序 |
| [BT Remote（App Store）](https://apps.apple.com/app/id6778921831) | 另行安装。通过蓝牙 HID 向目标设备发送输入，Windows 端无需安装软件 |

## 第一次使用

> 两款辅助应用使用本地签名，未经过 Apple 公证。请从本仓库下载。也可以[从源码构建](#从源码重建)。应用会使用权限操作其他程序和处理鼠标输入，授权前请核实来源。

1. **安装依赖**。下载商店版 BT Remote，确认应用在 `/Applications/BTRemote.app`。这份代码配合 0.0.4 的英文界面开发。若界面名称或布局变化，先确认 Setup 和 Direct Input 仍可用。
2. **安装工具**。打开 [Releases](https://github.com/Rzmile/BTSwitch/releases/latest)，在 Assets 下载 `BTSwitch-1.9.1-macOS.zip` 并解压。把 BTSwitch 和「键鼠开关」拖到「应用程序」，或双击包内的 `安装.command`，两种方法选一种。安装脚本遇到同名应用会停下。请勿从压缩包里直接运行应用。
3. **配对**。先打开 BT Remote，允许蓝牙及所需的辅助功能，在 Setup 选 Low Energy，按需点 Start Advertising。在 Windows 的「设置 → 蓝牙和设备 → 添加设备 → 蓝牙」中选择这台 Mac 对应的设备。如有配对码，请核对一致再确认。
4. **确认接收端**。在 BT Remote 的 Setup 中通过设备信息按钮把已核实的目标别名改成 **`Windows`**（区分大小写），仅勾选它。保持 Direct Input 关闭，停留在 Setup。不要根据列表顺序猜测 [Unknown] 的身份。
5. **首次授权**。打开 BTSwitch，在 macOS「隐私与安全性」按提示授权操作 BT Remote。要使用鼠标合并，点菜单栏「检查鼠标合并权限」。部分系统将相关选项列在「系统与 App 保护覆盖」。权限可能允许控制整台 Mac 和访问其他应用数据，只给已核实的程序授权。若不授权鼠标合并，将保留原速。
6. **验收**。看到 ⇄ 后按下并松开 ⌃⌥，等菜单栏显示 Win，再在 Windows 空白记事本用无敏感内容试打、移动、滚动。再次按 ⌃⌥，确认 Mac 恢复控制。

换机要重新配对、核对设备和授权。仓库不保存系统授权、蓝牙密钥、配对记录、账户数据或快捷指令数据库。蓝牙方案只共享输入，不同步剪贴板。

## 日常操作

- 日常切换用 ⌃⌥。首次启动后，菜单栏的 … 表示正在等设备，⇄ 表示在 Mac 侧，Win 表示转发中。看到 **Win ?** 请暂停输入敏感信息，先检查 Direct Input 和设备勾选。
- 想完全停止时先切回 Mac，再点「键鼠开关」。若两个应用都已开启，它会正常退出两者。否则会启动未运行的应用。完全退出会断开蓝牙连接，部分 Windows 设备再次连接时需要重新配对。
- 还原控制中心按钮时，在「快捷指令」中新建「键鼠开关」，添加「打开 App」动作并选择「键鼠开关.app」。如系统支持，在控制中心编辑控件，添加指向该快捷指令的控件。也可直接使用应用或双击 `键鼠开关.command`。
- 在 Mac 侧点 **⇄ → Windows 鼠标频率**，可选 125、167（默认）、200、250 Hz 或不限频。下次切入 Windows 生效。167 Hz 约每 6 ms 合并一次移动。它只改变转发时的目标间隔，不修改硬件回报率，也不保证 Windows 实收频率。停手有拖尾时先试 125 Hz。

## 常见问题

| 现象 | 检查项 |
| --- | --- |
| Win ? 或不切换 | 确认 Setup 已打开、没有弹窗、唯一的 Windows 已订阅并勾选。恢复时先用本机设备关闭 Direct Input。 |
| 更换程序后失效 | 本地签名可能变化。核实应用来源，再在系统设置中移除失效的 BTSwitch 授权，重新添加应用程序目录中的新版。 |
| Windows 搜不到 | 先看已有配对、蓝牙广播和连接状态。确认旧配对失效后再移除相应设备并重新配对，重新核对别名。 |
| Ctrl + 滚轮无法缩放网页 | 检查 Mac 辅助功能的「使用滚动手势配合修饰键来缩放」，若冲突可自行改键。 |
| 切换时出现设置窗口 | 默认开启「无窗口切换」，焦点获取失败时会进入兼容模式。详见使用说明。 |

## 从源码重建

两个自制应用的编译目标是 macOS 13 及以上，包含 arm64 与 x86_64。BT Remote 的系统要求以商店为准。程序采用本地临时签名，未做 Apple 公证。若系统阻止打开下载的应用，请核验来源、阅读代码并在新 Mac 上自行构建，无需关闭系统安全保护。

在本仓库源码根目录执行以下命令。缺少开发工具时先运行 `xcode-select --install`，等待安装完成。

```bash
bash 安装.command     # 运行测试、编译并安装，不覆盖已有应用
```

只想检查源码时运行 `bash build.sh`，输出位置记录在 `build/last-success`。运行 `bash scripts/package.sh` 生成通用压缩包及 SHA-256 校验文件。测试需要已登录的 Mac 图形会话，覆盖切换条件、鼠标事件、档位记忆、开关启停与失败回滚。测试不连接真实 Windows，配对和实际延迟需在目标设备上确认。

## 反馈和贡献

[提建议或报错](https://github.com/Rzmile/BTSwitch/issues/new/choose)可以直接写中文。想自己修改时，请先 Fork，再向 `main` 提交 Pull Request，由维护者审阅合并。详见[贡献指南](CONTRIBUTING.md)。反馈问题时请附 macOS、Windows、BT Remote 与 BTSwitch 版本，以及复现步骤、菜单栏状态和预期表现。请勿上传配对码、设备标识、私人窗口截图或输入内容。修改后请执行 `bash build.sh`，并说明是否实测了双向切换。

## 维护提示

- [BTSwitch.m](src/BTSwitch.m) 负责读辅助功能树、校验接收端、切换焦点和处理退出。上游更新后可先检查这里的控件标签。
- [Rules.h](src/Rules.h)、[Chord.h](src/Chord.h)、[Guard.h](src/Guard.h) 分别处理目标判断、修饰键序列及转发保护。设备别名只是筛选条件，不能证明设备身份。
- [Motion.h](src/Motion.h) 计算目标间隔和位移。[WinMotion.h](src/WinMotion.h) 在转发期间安装事件监听，结束时撤销。按钮与滚轮不降频。
- [Switch.m](control/Switch.m) 负责进程启停。命令行可用 `./键鼠开关.command status` 查看状态，或传入 `on`、`off`。
- [使用说明](src/使用说明.txt) 包含切换细节。两款自制工具不联网、不记录输入内容。第三方 [BT Remote](https://github.com/jqssun/darwin-bt-remote) 独立安装，本项目未分发其代码或二进制。

## 开源许可

BTSwitch 和键鼠开关采用 [MIT 许可证](LICENSE)。欢迎复用和修改，请保留版权及许可声明。独立安装的 [BT Remote](https://github.com/jqssun/darwin-bt-remote) 由其上游项目单独授权，本仓库的 MIT 许可不覆盖该应用。
