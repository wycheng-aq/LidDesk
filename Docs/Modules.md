# LidDesk modules · 模块对照

This comparison uses the 33 use cases on the public [Clamshell modules page](https://clamshell.dev/modules). It describes the scope of **LidDesk 0.10.2**. We did not test a competing binary or reuse its implementation. A match here says nothing about long-term reliability.

以下按 [Clamshell 公开功能页](https://clamshell.dev/modules) 的 33 个场景逐项核对。依据是公开描述和 LidDesk 的实现。没有对竞品二进制做实测。**有对应功能不代表已在实机覆盖全部情况。**

| Mark | Scope | Count |
| --- | --- | ---: |
| ✓ | A direct control or command exists · 有直接可用的入口 | 14 |
| ◐ | A narrower workflow or different outcome · 部分覆盖 | 7 |
| — | No equivalent in this build · 未提供 | 12 |

## Agents · Agent

| # | Use case | | LidDesk |
| --- | --- | :-: | --- |
| 1 | Agent status · 任务状态 | ✓ | Menu and Tasks show local hook events and job holds. 菜单和任务页显示已接入的任务。 |
| 2 | Notifications · 提醒 | ◐ | Optional sound and menu indicator. 无弹窗或手机推送。 |
| 3 | Finish before sleep · 完成后休眠 | ◐ | Follow jobs, then release after a 120 s quiet period for hooks. 释放本程序的保活，无法保证系统立即休眠。 |
| 4 | Arm on work · 随任务启动 | ✓ | Enable local hooks and automation. 仅在主程序运行且开盖、已解锁、通过检查时开启。 |
| 5 | Lid logo lighting · 外壳标志灯 | — | No hardware lighting control. 不控制机身灯光。 |
| 6 | GUI work · 屏幕交互 | ✓ | Desktop mode, six-digit challenge and separate observation tool. 桌面模式、动态数字验证与独立检测器。 |
| 7 | Resume after a usage reset · 配额恢复 | — | No quota scraping, scheduled wake or resubmission. 不读取配额或代替用户重发任务。 |

## Power · 电源

| # | Use case | | LidDesk |
| --- | --- | :-: | --- |
| 8 | Start on AC · 接电开启 | ✓ | AC trigger plus an independent AC-only limit. 可把接电作为触发条件，或把拔电设为必须停止。 |
| 9 | Always-on server · 长期服务器 | ◐ | A supervised background session can run without a timer. 不支持无人值守重启、登录或从已合盖状态启动。 |
| 10 | Low Power Mode · 低电量模式 | — | No system power profile change. 不切换系统低电量模式。 |
| 11 | Battery budget · 电量预算 | ✓ | Fixed threshold from starting charge, never below 30%. 开盖重连不会重置本次预算。 |
| 12 | Suppress system wakes · 阻止系统唤醒 | — | No global wake policy changes. 保留系统唤醒策略。 |
| 13 | Boot on lid open · 开盖开机 | — | No firmware or NVRAM changes. 不修改固件设置。 |
| 14 | Fan control · 风扇控制 | — | Temperature or thermal pressure can stop a session. 温度保护不调节风扇。 |
| 15 | Bluetooth · 蓝牙 | — | Radio settings stay untouched. 不切换蓝牙。 |

## Time & work · 时长与任务

| # | Use case | | LidDesk |
| --- | --- | :-: | --- |
| 16 | Idle detection · 空闲检测 | ◐ | Input idle timer excludes time with tracked jobs. 无法自动判断所有备份、下载或其他程序的活动。 |
| 17 | Open-lid awake · 开盖保活 | ✓ | Prevent idle system sleep until lid close. 仅开盖模式不接管合盖。 |
| 18 | Finish a job · 跟随进程 | ✓ | Run a command or watch an existing PID. 进程退出时释放自己的请求，不扫描命令行内容。 |
| 19 | Sleep timer · 定时结束 | ◐ | Optional 1–1440 minute session. 没有音乐淡出或强制休眠，0 表示不设定时。 |

## Automation · 自动化

| # | Use case | | LidDesk |
| --- | --- | :-: | --- |
| 20 | Remote connection · 远程访问 | ◐ | Current user’s remote terminal records only. 无登录记录的 SSH、屏幕共享和其他远程工具可能无法识别。 |
| 21 | Shortcuts · 快捷指令 | ✓ | Run named shortcuts once on confirmed closure or clean reopening. 仅运行用户指定的快捷指令，外部效果由指令决定。 |
| 22 | Running app · 应用 | ✓ | Match bundle ID. 按指定应用标识匹配进程。 |
| 23 | Network · Wi-Fi | ✓ | Exact SSID on AC when readable. 无法读取网络名时不触发，不主动申请定位授权。 |
| 24 | Schedule · 时段 | ✓ | One local daily interval, including overnight. 支持跨午夜，不能自动唤醒已休眠的 Mac。 |
| 25 | Drive · 外接卷 | ✓ | Match a named, mounted, non-internal local volume. 按已挂载的本地外接卷名匹配。 |

## Sound, privacy & peripherals · 声音、隐私与外设

| # | Use case | | LidDesk |
| --- | --- | :-: | --- |
| 26 | Caps Lock indicator · 键盘指示灯 | — | No LED writes. 不修改键盘指示灯。 |
| 27 | Close confirmation · 合盖提示音 | ✓ | Optional chime after a confirmed close. 默认静音提示。 |
| 28 | Mute on close · 合盖静音 | ✓ | Supported outputs with a settable mute flag only. 只尝试恢复原输出设备，切换设备或恢复失败时请检查静音状态。 |
| 29 | Keyboard cleaning · 键盘清洁 | — | No input suppression. 不拦截系统键鼠事件。 |
| 30 | In-bag detection · 装包检测 | — | No motion or bag detection. 温度保护无法识别是否装包，移动前应停止会话。 |
| 31 | Password requirement · 强制密码 | ◐ | Requests a lock on closing in Background and on reopening in Desktop. 不改变密码、Touch ID 或解锁策略。 |
| 32 | External task light · 外置状态灯 | — | No lamp integration. 可选手机只读页仅显示状态。 |
| 33 | Eject before sleep · 休眠弹盘 | — | No forced volume unmounts. 不自动卸载外接卷。 |

## Other LidDesk tools · 额外工具

- [LidDesk Check](../Check/) observes an independent trial. [Compatibility](../Compatibility/) collects manually submitted results. 独立验证、结果卡与真实兼容性记录。
- [CLI, MCP and agent skill](../Agent/) provide bounded task holds. 命令行、MCP 和 Skill 对每项工作独立申请与释放。
- An opt-in phone view shows a few redacted fields. The local timeline keeps at most 150 transitions. 手机页只读，时间线可关、可清空。

**Evidence.** The [verification script](../Tests/verify.sh) covers simulated device and process behavior, hook replay, bundled resources and a loopback HTTPS server. Physical validation of the new modes, real client versions, audio routes and private networks is still needed. Only [reported observations](../Compatibility/) count as physical results.

**验证范围**见[测试脚本](../Tests/verify.sh)。模拟设备、进程退出、合成任务事件、本机 HTTPS 与签名检查都不能替代真实合盖测试。新模式、不同版本的客户端、音频设备和局域网仍需分别验证。
