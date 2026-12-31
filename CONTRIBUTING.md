# 参与 BTSwitch

想法、问题和代码都欢迎。首次反馈无需搭建开发环境。

## 提建议或报告问题

打开 [Issues](https://github.com/Rzmile/BTSwitch/issues)，搜索有没有相似问题。如果没有，点 [New issue](https://github.com/Rzmile/BTSwitch/issues/new/choose)，选择「提个建议」或「报告问题」。请说明想完成什么，以及目前遇到的困难。维护者可据此直接在项目里修改。

公开内容可能会被其他人复制或长期保存。请隐藏蓝牙标识、配对码、用户名和私人窗口内容。不要上传完整系统日志。

## 修改代码

1. 点右上角 **Fork**，复制到自己的 GitHub 账号。在自己的副本中创建新分支。大改动可以先开 Issue 讨论。
2. 一次解决一个问题。改动频率计算、设备判断或切换状态时，在 `src/test*` 增加对应测试。
3. 在已登录桌面的 Mac 上运行 `bash build.sh`。涉及输入转发时，尽量在两台设备上实测切换、拖动、点击、滚动、松键和返回 Mac。如未实测，请明确说明。请勿提交构建目录、个人配置、设备信息或日志。
4. 推送自己的分支，选择 **Contribute → Open pull request**。目标仓库选 `Rzmile/BTSwitch`，目标分支选 `main`。描述原因、改动和测试结果，有相关 Issue 时可以写 `Fixes #编号`。
5. 维护者审阅后决定是否合并。若需调整，继续推送到同一分支即可。请不要要求获取主仓库的写入权限。

## For contributors

[Open an issue](https://github.com/Rzmile/BTSwitch/issues/new/choose) to suggest a change or describe a bug. For code changes, fork the repository, create a branch, run `bash build.sh` in a macOS desktop session and open a pull request targeting `Rzmile/BTSwitch:main`. Include a concise explanation, test results and any permission changes. Redact private information. The maintainer reviews and merges contributions.
