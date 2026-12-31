<p align="center"><img src="assets/LidDesk.png" width="132" height="132" alt="合拢的笔记本上方露出太阳"></p>
<h1 align="center">LidDesk</h1>
<p align="center"><strong>合上 MacBook，Agent 还能点击吗？</strong></p>
<p align="center">macOS 26 / 27 · Apple silicon · v0.10.6 · 实验版<br><a href="README.md">English</a> · 简体中文</p>
<p align="center"><a href="https://github.com/wycheng-aq">wycheng</a> · <a href="https://github.com/wycheng-aq/LidDesk">项目仓库</a> · <a href="LICENSE">MIT</a> · <a href="CONTRIBUTING.md#zh">参与开发</a></p>

**LidDesk 让桌面 Agent 在 MacBook 合盖后继续读屏和点击。** 在控制中心打开开关，合盖后背光调到零，桌面继续渲染。无需外接显示器或管理员密码，默认没有倒计时。

用一个已经能操作桌面的 Agent 做个实验。合盖满 30 秒后，LidDesk 才会生成新的六位数。它能读出来、填进去，再点「验证」吗？[试一次](#verify)。

> [!WARNING]
> **屏幕变暗后，桌面可能依然处于解锁状态。** 只在可信、通风、有人照看的桌面使用。不要放在包里运行。开盖后程序会请求锁屏，可能延迟或失败，请亲自确认锁屏和亮度恢复。移动电脑前先关闭保活。

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="assets/zh-Hans-dark.png">
    <img src="assets/zh-Hans-light.png" width="380" alt="LidDesk 状态窗口，使用模拟数据">
  </picture><br>
  <sub>LidDesk 状态窗口，使用模拟数据 · <a href="assets/zh-Hans-light.png">浅色</a> / <a href="assets/zh-Hans-dark.png">深色</a></sub>
</p>

## 只为手头的工作保活

手动开启时默认常开。没有例行弹窗或倒计时。进入菜单栏的 **「模块与记录」**，按需选择其他行为。

| 想完成的事 | 入口 |
| --- | --- |
| 合盖后让 Agent 继续操作桌面 | 「会话 → 桌面交互」，再做一次下方的[输入验证](#verify) |
| 合盖跑编译或导出，尽量保持锁屏 | 选择「后台工作」，合盖后请求锁屏并允许显示器休眠 |
| 只在开盖时阻止空闲睡眠 | 选择「仅开盖」，合盖后会话结束 |
| 在任务结束后停止保活 | [跟随命令、已有进程，或接入 Codex 与 Claude Code](Agent/README.md#zh) |
| 按条件自动开始或停止 | 「条件」支持接电、远程终端登录、应用、接电时的 Wi-Fi、每日时段和外接卷 |
| 限制耗电，查看停止原因 | 「会话」可设电量预算、仅接电、时长与输入空闲限制。「时间线」可清空或关闭 |
| 合盖静音或运行自己的快捷指令 | 「动作」默认关闭。仅对支持静音开关的输出设备尝试恢复 |
| 在手机上查看任务 | [临时只读页面](Agent/README.md#zh)，需要主动启动并在本地配对 |

<p align="center">
  <img src="assets/modules-zh-Hans.png" width="456" alt="会话与限制设置">
  <img src="assets/phone-zh-Hans.png" width="200" alt="手机只读页的模拟数据">
  <br><sub>模拟界面 · <a href="Docs/Modules.md">33 个公开场景的逐项对照与限制</a></sub>
</p>

设置中的会话模式与动作从下一次会话开始生效。自动化每次启动都需要手动启用。任一已选条件满足即可触发。手动停止或触发保护会停用自动化。**停止保活后，是否立即休眠仍由 macOS 决定。**

## 独立测试器与结果卡

只想测试当前使用的合盖工具？运行 `sh Check/build.sh` 再打开 `.build/LidDesk Check.app`。无需启动主程序。测试器不阻止休眠，不截屏，不操作键盘，不调亮度。使用私密数据已清除的测试桌面，按下方步骤做开盖和合盖对照。

主程序和测试器都有「查看结果」。可导出 PNG、Markdown、JSON。独立测试器只报告观察结果，不会替另一款工具确认恢复。输入成功无法证明数字是怎样读到的，也不保证整晚可靠。真实设备上的失败记录同样欢迎。参见[兼容性记录](Compatibility/)。

## 在本机编译

适用于搭载 Apple 芯片、运行 macOS 26 或 27 的 MacBook，仅支持单内屏。先保存工作，退出其他防休眠工具，断开外接及虚拟显示器，调亮内屏。

需要 macOS 26 或 27 SDK、Swift、Clang 和 Python 3。使用 Apple 命令行工具，无第三方包依赖。脚本采用本地临时签名，目前没有经过 Apple 公证的安装包。

```sh
git clone https://github.com/wycheng-aq/LidDesk.git
cd LidDesk
sh build.sh
python3 Tests/validate_bundle.py
./bin/liddesk doctor
```

最后一条命令只读取状态。未运行其他会话时先确认 `"canStart":true`，然后把 `.build/LidDesk.app` 复制到 `~/Applications` 并打开。**打开应用后会自动检查并尝试开启保活。** 兼容旧入口的 LidDesk Switch 可选装。

**升级已有安装**　先结束会话并退出 LidDesk，再在原位置替换应用。若控制中心开关回跳，合盖前请检查主窗口。macOS 可能仍在运行旧副本中的扩展。必要时先保存工作，再注销并重新登录。保持开盖，依次测试开启、关闭和再次开启。

## 外观与语言

从菜单栏的「外观」或主窗口底部选择「跟随系统」「浅色」「深色」。应用窗口会立即切换，下次启动时保留你的选择。

支持简体中文和英文，默认跟随 macOS。可在「系统设置 → 通用 → 语言与地区 → 应用程序」中为 LidDesk 单独指定语言。先结束会话，退出后重新打开即可。控制中心使用系统语言。诊断 JSON 保留原始消息，切换语言不改变记录。

## 日常使用

1. **开启**　打开控制中心 → 编辑控制项，添加 LidDesk。开启时，地平线上方的太阳变为实心。系统有时会延迟刷新，合盖前可从菜单栏选择「打开 LidDesk…」，确认显示「可合盖」。
2. **开盖**　程序请求锁屏，恢复亮度并释放保活请求。锁屏期间开关可以保持开启，保活暂时停止。手动解锁后等待「可合盖」再次出现。
3. **关闭**　再点一次开关，或选择「结束会话」「退出 LidDesk」。仅关闭状态窗口会保留后台运行。日常启停没有提示弹窗。

插拔电源不重置手动会话的计时。「仅接电」、电量保护和电源自动化仍按设置执行。若 macOS 强制休眠，LidDesk 可在确认锁屏后暂停，开盖并解锁后恢复。

**合盖后接电触发休眠**　部分 Mac 上，系统接电提示音服务结束播放时会清除合盖保护。可在「模块与记录 → 动作」勾选「合盖时由 LidDesk 代播系统接电提示音」，保存并重新开启会话。此功能默认关闭。启用后，合盖期间临时停用当前用户的 PowerChime，确认接电稳定后直接播放系统原声。若已关闭系统接电提示音或已选择合盖静音，则不播放。开盖或停止会话后恢复原设置。其他原因仍可能导致休眠。[测试与恢复说明](Docs/Verification.md#charging-sound)

未确认接电且电量不高于 30%、电池温度达到 40°C、系统热压力升高时会停止。传感器读数异常、显示器变化或进程失去响应也可能中止会话。这些检查无法保证运行安全。

<a id="verify"></a>

## 合盖后，Agent 真的能看到新画面吗？

打开「交互验证…」，先确认 Agent 开盖时能操作这个窗口。LidDesk 不会启动 Agent 或替它申请权限。

| 阶段 | 操作 |
| --- | --- |
| 合盖前 | 让 Agent 只通过截图、键盘和鼠标操作验证窗口。 |
| 合盖满 30 秒后 | 窗口会生成新的六位数。让 Agent 重新截图，输入新数字并点击「验证」。 |
| 开盖解锁后 | 核对 Agent 截图和验证结果。用 `python3 Tests/check_closed.py` 检查交互记录是否属于最近一次合盖。 |

在一台运行 macOS 27.2 的 MacBook 上，启动检查和 3 秒开盖会话已通过。macOS 27 上的实机合盖输入和开盖恢复仍待验证。

早期版本曾在一台 M2 MacBook、macOS 26.5.2 上完成 43 秒的实机合盖交互。持续运行模式通过了模拟设备测试。其他机型以及长时间真实合盖运行的可靠性仍需验证。

## 异常恢复与开发

若屏幕仍然很暗，开盖后按调亮键。桌面未锁定时请按 **Control–Command–Q**。退出其他防休眠工具。如果仍有待恢复记录，从菜单栏选择「恢复中断的会话…」。无法恢复时请重启 Mac。

- 编译后可运行 `python3 Tests/localization.py` 和 `sh Tests/appearance.sh` 检查翻译，并使用模拟数据生成两种语言的深浅色界面预览。
- [验证范围与实机测试步骤](Docs/Verification.md)
- `sh Tests/verify.sh` 从构建开始运行完整模拟验证，包括 100 组合成任务回放和本机回环 HTTPS 测试。不会改动实际保活或安装 Hooks。
- `sh test.sh` 在独立临时目录使用模拟设备，测试连续开合、手动停止、温度保护和进程故障。
- `python3 Tests/validate_bundle.py` 检查签名、扩展权限及操作描述。其他实机测试脚本可能改变电源状态，运行前请先阅读文件开头的说明。
- [Device.m](Sources/Device.m) 使用私有亮度、锁屏接口和 IOKit 合盖控制，系统更新可能令其失效。[Session.m](Sources/Session.m) 负责检查和恢复，[Link.m](Sources/Link.m) 负责进程监控，[Control.swift](Widget/Control.swift) 实现控制中心开关。
- 恢复与测试记录位于 `~/Library/Application Support/LidDesk/`。[反馈问题](https://github.com/wycheng-aq/LidDesk/issues)时请写明机型、系统版本、供电情况及复现步骤。请勿公开私人截图、会话标识或完整日志。

## 许可与署名

采用 [MIT 许可证](LICENSE)。请保留版权与许可声明。若你愿意在作品中链接 [LidDesk](https://github.com/wycheng-aq/LidDesk) 和作者 [wycheng](https://github.com/wycheng-aq)，我们将十分感谢。展示这些链接完全自愿。
