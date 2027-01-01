# BTSwitch 1.11.0 · 图片测试

两端升级后复用原有的经典蓝牙加密连接。图片按 4 KiB 分块发送，主动限制在约 200 KiB/s，界面每秒刷新约五次。只在切换时读取新内容。图片会被重新编码，没有文件传输或云端中转。收到百分之百后仍需等写入确认。切换过快可能取消同步。

- 在 Mac 菜单选“图片测速（不改剪贴板）”。已配对时也可用启动参数 `--test-images` 在 15 分钟内首次连接到兼容版本时测一次。只回显程序生成的图并逐字节比对，保留最近一次的字节数和两个方向的用时。
- 运行 `python3 -B tests/macos/run.py` 可在专用剪贴板和模拟链路上测试 PNG、Windows DIB 转换、进度、取消、剪贴板冲突与文字回归。模拟对端没有调用 Windows 系统剪贴板 API。
- 实际粘贴验证请在两端分别复制一张非敏感截图，切换并等待 ✓，然后粘贴到支持图片的应用。检查方向、颜色和清晰度。

## 图片双机实测

使用 Beta 1 的 Mac 构建 25 与 Windows x64 接收端，在已建立的蓝牙连接上传输一张 169,499 字节的合成 PNG。两轮回传内容都与原始字节一致。

| 方向 | 第一轮 | 第二轮 |
| --- | ---: | ---: |
| Mac → Windows | 5.437 秒 | 4.852 秒 |
| Windows → Mac | 5.752 秒 | 6.387 秒 |

结果只涵盖传输和回显，不包含系统剪贴板写入、图片编解码或应用粘贴。没有同时测量 Windows 端键鼠输入延迟。

## 构建 26 回归测试

模拟器覆盖了等待握手时切换、重连后发送图片、重连期间复制新内容、取消后不再发送、图像格式转换和编码缓冲区边界。使用 `python3 -B tests/macos/run.py --memory` 可追加反复取消与 1000 次短连接切换测试。测试用独立剪贴板，不需要运行 Windows 接收端。

以下为历史文字版记录。

# BTSwitch 1.10.1 · 文字剪贴板验证记录

## Mac 构建 24

建立新连接时，先等待蓝牙状态回调，给经典蓝牙设备列表留出初始化时间，再请求打开原通道。已连接的切换不重复等待。同一个蓝牙地址在系统列表中出现多次时只查询一次。Windows 端沿用 1.10.1。

普通启动和菜单中的“测试文字连接”均不写入测试内容。开发者可在首次启动时显式传入 `--test-windows-write` 进行一次实机写入验证。此操作会替换 Windows 剪贴板。仅在已有配对、同步未暂停且 120 秒内首次连接成功时，向已认证的 1.10.1 接收端发送独立测试剪贴板中的固定短句。无论是否成功都不自动补发。收到 Windows 写入确认只说明写入 API 成功，实际粘贴与反向同步需要另外验证。

### 双机实测

使用 Mac 构建 24 和 Windows x64 1.10.1，通过已保存的配对建立经典蓝牙连接。两次切换使用同一条连接。

| 方向 | 核对结果 |
| --- | --- |
| Windows → Mac | 在 Windows 复制 8 个 ASCII 字符，切回 Mac 后逐字节比对，内容一致。 |
| Mac → Windows | 在 Mac 复制另一段测试文字，切换后收到 Windows 写入成功确认。接收端在系统剪贴板写入完成、序号有效后才发送该确认。 |

本轮未直接观察 Windows 目标应用的粘贴结果。最后一次切回 Mac 时没有检测到 Windows 新复制的文字，因此未验证同一段文字的完整往返。这组实测使用已有配对，首次自动发现和其他蓝牙适配器仍需单独测试。

## 1.10.1 连接复用

Mac 在有配对记录时自动验证，连接失败后按 2、6、15、40 秒间隔限次重试。单次打开改用异步 RFCOMM，最多等候约 9 秒。Windows 通过 [WSASetService](https://learn.microsoft.com/en-us/windows/win32/bluetooth/bluetooth-and-wsasetservice) 发布服务，Mac 通过系统 SDP 查询定位。未配对的电脑不会被扫描。首次需两端确认，未知设备不能获取旧的配对密钥。暂停、忘记配对或退出时断开。旧接收端只支持单次模式。

模拟同一个 Mac 助手连续切换 1,000 次，再用单独连接完成 6 次上限测试。验证首次确认、拒绝、已知设备重连、旧端兼容和无变化场景。这组仿真不涉及 Windows 蓝牙驱动、SDP 和系统剪贴板，不能用于估计实机延迟。

## 1.10.0 单次连接基线

本次使用 Apple Silicon Mac、Go 1.26.12、独立 macOS 剪贴板和合成文字。协议测试用内存管道，助手测试用本机 Unix 套接字模拟蓝牙分片。没有通过校园网、热点或公网中继发送文字，没有访问系统通用剪贴板。

## 测了什么

- 双向 TLS 会话传递普通文字、网址、中文、表情、缩进和换行。测试配对不匹配、旧会话、重复返回、无变化、目标已更新、旧文件协议、传输截断及 64 KiB 上限。
- 验证 Windows UTF-16 与 UTF-8 的往返转换、CRLF、空字符、无结束符和损坏的代理项。用合成格式标记检查 Windows 文件、图片与隐私过滤。
- Mac 测试使用独立 NSPasteboard。覆盖含文字的文件与图像、保密标记、暂停恢复、接收后防回传以及避免覆盖较新的本地复制。
- 联合仿真保留原 Mac 剪贴板处理和助手程序，以本机通道替换蓝牙设备。单独的模拟 Windows 端检查往返文字，测试正常、满载、无变化、同时复制和取消。两个助手进程独立运行，跨连接会话另由 Go 测试验证。
- Windows x64 完成交叉编译及静态检查。Mac 完成 arm64 和 x86_64 构建与签名检查。

## 数据量与延迟

每次切换重新连接。表中为一次切换中双向合计的 TLS 流量，包含握手和应用确认，不含蓝牙帧。本轮两个方向的测量结果相同。复现时底层工具和分片可能导致少量差异。

| 文字字节数 | 开始或返回一次的流量 |
|---:|---:|
| 0 | 4,083 B |
| 256 | 4,363 B |
| 1,024 | 5,132 B |
| 10,240 | 14,393 B |
| 65,536 | 69,843 B |

### 单次同步用时（毫秒）

下表沿用构建 19 的速度仿真。每格依次为 Mac → Windows 和 Windows → Mac。每个方向各跑 7 次取中位数，共 168 次。

| 纯文字 | 50 kB/s | 100 kB/s | 200 kB/s |
|---|---:|---:|---:|
| 256 B | 179.3 / 184.4 | 128.9 / 134.2 | 101.6 / 102.8 |
| 1 KiB | 205.1 / 208.5 | 137.7 / 141.0 | 106.3 / 110.2 |
| 10 KiB | 423.8 / 426.8 | 251.1 / 254.4 | 166.2 / 164.8 |
| 64 KiB | 1758.4 / 1765.2 | 925.9 / 923.8 | 511.2 / 512.3 |

模拟通道按每秒 50,000、100,000 和 200,000 字节节流，两端都按最多 990 字节的分片延时。包含本机助手进程启动、加密握手、数据传输及模拟剪贴板处理。系统调度也会产生额外延迟。测试没有真实蓝牙建链、键鼠转发干扰和 Windows 系统调用。

实机上打开 Mac 菜单，查看“最近同步”。从确认切换开始计时，到收到 Windows 写入确认或写好 Mac 剪贴板为止，包含真实建链。仅保留两个方向各自最近一个成功用时，退出即清除。使用“测试文字连接（不传内容）”可单独测建链、握手和空消息。

## 内存与退出检查（1.10.0，构建 20）

同一 Mac 测试进程复用一个剪贴板控制器，先连续 25 次取消大段文字并立即重试，再运行 500 个往返。每第五个往返使用 64 KiB 边界样本，其余为 1 KiB。测试程序用独立剪贴板和模拟蓝牙通道，不包含日常使用中的 BT Remote、真实键鼠事件和 Windows 系统进程。

| 已完成切换数 | Mac 测试进程物理内存 | 文件描述符 | 残留子进程 |
| ---: | ---: | ---: | ---: |
| 20 | 8.61 MiB | 3 | 0 |
| 200 | 8.81 MiB | 3 | 0 |
| 400 | 8.97 MiB | 3 | 0 |
| 800 | 8.66 MiB | 3 | 0 |
| 1,000 | 8.55 MiB | 3 | 0 |

传输期间，单独的助手进程采样最高 6.19 MiB。该测试助手在同一进程模拟 Windows 对端。物理内存采样可能漏掉瞬时峰值。取消时等旧助手退出后才能开始下一次同步，不排队保存文字。

另外 5,000 次本地协议仿真中，测试进程主动垃圾回收后，堆内存六次采样在 679～714 KiB 间。接收程序不会在每次切换时强制回收。Windows 文字格式转换的基准测试每项跑 300 次，以下为单次编码加解码的累计临时分配量，不表示程序的常驻内存。

| 合成样本 | 调整前 | 调整后 |
| --- | ---: | ---: |
| 1 KiB 英文 | 24,320 B | 3,328 B |
| 混合中文和表情 | 1,058,176 B | 245,760 B |
| 64 KiB 换行符 | 4,187,520 B | 335,872 B |

实际 Windows 工作集、私有提交及句柄数可在接收窗口按 M 再回车查看。建议对比连接前、多次切换后和闲置时的数值。峰值只反映此前达到过的最高值。计数器来自 [Windows 进程内存信息](https://learn.microsoft.com/en-us/windows/win32/api/psapi/ns-psapi-process_memory_counters_ex)和[句柄计数](https://learn.microsoft.com/en-us/windows/win32/api/processthreadsapi/nf-processthreadsapi-getprocesshandlecount)。程序不保存这些采样或剪贴板历史。

## 复现

```sh
bash build.sh
(cd bridge && go test -race -count=1 -v ./...)
python3 tests/macos/run.py --speed --memory
(cd bridge && BTS_MEMORY_TEST=1 go test -count=1 -v -run '^TestSessionLifetime$' -bench '^BenchmarkClipboardCodec' -benchtime=300x -benchmem .)
```

## 双机验收

1. 保持校园网设备隔离，先用菜单测试文字连接。只需系统蓝牙，不需要局域网 IP 或防火墙例外。
2. Mac 文本编辑复制中文网址与多行代码，切换到 Windows 记事本，确认 Win✓ 后粘贴。修改文字后反向操作，确认 ⇄✓ 后粘贴。
3. 不复制再来回切换。两端都应保留原内容。测试暂停、图片或文件复制、蓝牙断开和快速返回。
4. 记录建链时长、按键到 ✓ 的时间以及鼠标并发体验。不要分享配对码、蓝牙地址、剪贴板正文或个人截图。

## 平台依据

- Windows 使用 [Bluetooth socket](https://learn.microsoft.com/en-us/windows/win32/bluetooth/bluetooth-and-socket)、[剪贴板序号](https://learn.microsoft.com/en-us/windows/win32/api/winuser/nf-winuser-getclipboardsequencenumber)和 [CF_UNICODETEXT](https://learn.microsoft.com/en-us/windows/win32/dataxchg/standard-clipboard-formats)。隐私过滤参考[微软剪贴板格式说明](https://learn.microsoft.com/en-us/windows/win32/dataxchg/clipboard-formats)。
- Mac 使用 [IOBluetoothDevice](https://developer.apple.com/documentation/iobluetooth/iobluetoothdevice) 和 [NSPasteboard](https://developer.apple.com/documentation/appkit/nspasteboard)。写入时指定[仅本机可用](https://developer.apple.com/documentation/appkit/nspasteboard/contentsoptions/currenthostonly)，跳过[行业约定的保密和临时标记](https://nspasteboard.org/)。普通文字没有可靠的敏感内容标识。
