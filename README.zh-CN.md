<p align="center"><img src="assets/LidDesk.png" width="132" height="132" alt="合拢的笔记本上方露出太阳"></p>
<h1 align="center">LidDesk</h1>
<p align="center"><strong>合上 MacBook，让桌面 Agent 继续读屏、输入和点击。</strong></p>
<p align="center">macOS 26 · Apple 芯片 · 实验版 · <a href="README.md">English</a></p>

只要终端还在跑，编译就有机会继续。需要截图和点击的 Agent 还得拿到实时画面。LidDesk 尝试让内屏在合盖后继续渲染，同时把背光调到零。控制中心一键开关，无倒计时，无需外接屏幕、虚拟显示器或管理员辅助进程。

> [!WARNING]
> **屏幕变暗后，桌面可能依然处于解锁状态。** 只在可信、通风、有人照看的桌面使用。不要放在包里运行。开盖后程序会请求锁屏，可能延迟或失败，请亲自确认锁屏和亮度恢复。移动电脑前先关闭保活。

<details>
<summary>查看模拟设备上的状态窗口</summary>
<p align="center"><img src="assets/zh-Hans-active.png" width="420" alt="查看模拟设备上的状态窗口"></p>
</details>

## 在本机编译

适用于搭载 Apple 芯片、运行 macOS 26 的 MacBook，仅支持单内屏。先保存工作，退出其他防休眠工具，断开外接及虚拟显示器，调亮内屏。

需要 macOS 26 SDK、Swift、Clang 和 Python 3。使用 Apple 命令行工具，无第三方包依赖。脚本采用本地临时签名，目前没有经过 Apple 公证的安装包。

```sh
git clone https://github.com/wycheng-aq/LidDesk.git
cd LidDesk
sh build.sh
python3 Tests/validate_bundle.py
.build/LidDesk.app/Contents/MacOS/LidDesk --status
```

最后一条命令只读取状态。先确认 `"preflight":"ok"` 且 `"pending":false`，然后把 `.build/LidDesk.app` 复制到 `~/Applications` 并打开。**打开应用后会自动检查并尝试开启保活。** 兼容旧入口的 LidDesk Switch 可选装。

## 界面语言

支持简体中文和英文，默认跟随 macOS。可在「系统设置 → 通用 → 语言与地区 → 应用程序」中为 LidDesk 单独指定语言。先结束会话，退出后重新打开即可。控制中心使用系统语言。诊断 JSON 保留原始消息，切换语言不改变记录。

## 日常使用

1. **开启**　打开控制中心 → 编辑控制项，添加 LidDesk。开启时，地平线上方的太阳变为实心。系统有时会延迟刷新，合盖前可从菜单栏选择「打开 LidDesk…」，确认显示「可合盖」。
2. **开盖**　程序请求锁屏，恢复亮度并释放保活请求。锁屏期间开关可以保持开启，保活暂时停止。手动解锁后等待「可合盖」再次出现。
3. **关闭**　再点一次开关，或选择「结束会话」「退出 LidDesk」。仅关闭状态窗口会保留后台运行。日常启停没有提示弹窗。

电量不高于 30%、电池温度达到 40°C、系统热压力升高时会停止。传感器读数异常、显示器变化或进程失去响应也可能中止会话。这些检查无法保证运行安全。

## 合盖后，Agent 真的能看到新画面吗？

打开「交互验证…」，先确认 Agent 开盖时能操作这个窗口。LidDesk 不会启动 Agent 或替它申请权限。

| 阶段 | 操作 |
| --- | --- |
| 合盖前 | 让 Agent 只通过截图、键盘和鼠标操作验证窗口。 |
| 合盖满 30 秒后 | 窗口会生成新的六位数。让 Agent 重新截图，输入新数字并点击「验证」。 |
| 开盖解锁后 | 核对 Agent 截图和验证结果。用 `python3 Tests/check_closed.py` 检查交互记录是否属于最近一次合盖。 |

早期版本曾在一台 M2 MacBook、macOS 26.5.2 上完成 43 秒的实机合盖交互。持续运行模式通过了模拟设备测试。其他机型以及长时间真实合盖运行的可靠性仍需验证。

## 异常恢复与开发

若屏幕仍然很暗，开盖后按调亮键。桌面未锁定时请按 **Control–Command–Q**。退出其他防休眠工具。如果仍有待恢复记录，从菜单栏选择「恢复中断的会话…」。无法恢复时请重启 Mac。

- `sh test.sh` 在独立临时目录使用模拟设备，测试连续开合、手动停止、温度保护和进程故障。
- `python3 Tests/validate_bundle.py` 检查签名、扩展权限及操作描述。其他实机测试脚本可能改变电源状态，运行前请先阅读文件开头的说明。
- [Device.m](Sources/Device.m) 使用私有亮度、锁屏接口和 IOKit 合盖控制，系统更新可能令其失效。[Session.m](Sources/Session.m) 负责检查和恢复，[Link.m](Sources/Link.m) 负责进程监控，[Control.swift](Widget/Control.swift) 实现控制中心开关。
- 恢复与测试记录位于 `~/Library/Application Support/LidDesk/`。[反馈问题](https://github.com/wycheng-aq/LidDesk/issues)时请写明机型、系统版本、供电情况及复现步骤。请勿公开私人截图、会话标识或完整日志。
