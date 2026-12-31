# Verifying LidDesk · 验证说明

A task can be running while the desktop is unavailable. A working desktop does not establish that an agent saw a new screenshot. A successful release does not establish that macOS went to sleep. LidDesk records these observations separately.

任务在跑、桌面可用、Agent 读到新画面、会话成功清理、系统实际睡眠是不同的结果。请分别核对。

## Reproduce locally · 本机复现

Use an Apple silicon Mac with the macOS 26 or 27 SDK and Command Line Tools. Run `sh Tests/verify.sh` in a clean source checkout. It builds locally, uses fake devices for power tests and opens only a temporary loopback port for the phone test. It does not install hooks, enable a real session or require administrator rights.

| Test | What it exercises | What remains open |
| --- | --- | --- |
| [Bundle](../Tests/validate_bundle.py) | Ad hoc signatures, identifiers, version agreement, widget metadata, licenses, CLI and observer imports | Developer ID, notarization and distribution from a quarantined download |
| [Localization](../Tests/localization.py) and [appearance](../Tests/Appearance.m) | Bundled strings, both languages, light/dark AppKit rendering, stale-state label, preference controls | Physical Control Center refresh timing and VoiceOver testing |
| [Trials](../Tests/Trials.m) | Fresh code, change of screen, sampling gap, lock and filtered export | Who entered the answer and how the screenshot was obtained |
| [Device and worker](../Tests/Tests.m) and [limits](../Tests/Policy.m) | Simulated reopening, lock, timers, temperature, battery, interrupted processes, mute restoration | Real power transitions, audio routes, long jobs and ambient conditions |
| [Task replay](../Tests/Replay.m) | 2 sources × 10 synthetic event sequences × 5 timings, plus AC during lock or cleanup, cancellation and invalid history | Real hook delivery, missing turn IDs and client version differences |
| [Local integration](../Tests/integration.py) | A simulated host, subprocess exit, watching a PID, event adapters, concurrent holds, MCP discovery and disconnect | Behavior with a particular installed agent or MCP client |
| [Phone](../Tests/phone.py) | TLS verification, pairing, origin and host checks, field filtering and expiry on loopback | Mobile browser trust UI, local-network permissions, Wi-Fi changes and firewall behavior |

运行 `sh Tests/verify.sh` 会在本机编译并测试。电源、锁屏、音频和开合盖使用模拟设备。100 组任务回放由两种事件来源、十种场景和五种时序组成。它们是合成用例，不能用来估计真实用户的成功率。手机测试只监听临时回环端口。测试不会安装接入器或开启真实会话。

## macOS 27 readiness · macOS 27 启动检查

Run `./bin/liddesk doctor` with the lid open and no active session. In v0.10.5, `checks.supportedOS` replaces `checks.macOS26` and accepts macOS 26 and 27. If the battery has no top-level `Temperature`, LidDesk reads `BatteryData.Temperature` from each `AppleSmartBatteryPack` child. The highest reading must be below 40°C. Missing packs, invalid readings and elevated thermal pressure still block a session.

保持开盖并结束会话后，运行 `./bin/liddesk doctor`。从 v0.10.5 起，`checks.supportedOS` 替代 `checks.macOS26`，支持 macOS 26 和 27。若电池主节点没有温度字段，程序会逐个读取电池包的温度，按最高值判断。电池包缺失、温度无效、达到 40°C 或热压力升高都会阻止保活。

<a id="charging-sound"></a>

## Charger reconnect · 合盖插拔电源

On macOS 27.2, we observed `powerd` clear the clamshell setting when PowerChime released `com.apple.chimeOnAttach`. The kernel started clamshell sleep in the same millisecond. A later refresh could not keep the desktop online. The optional workaround saves the prior `com.apple.PowerChime` preference in the session journal before changing `ChimeOnNoHardware`. It asks only the system PowerChime app to quit. It plays the local `connect_power.aif` through NSSound without requesting a display wake. If interrupted, relaunch LidDesk to retry preference restoration. Use **Recover Interrupted Session** if a record remains.

For a supervised trial, enable the option, start a fresh desktop session on AC, close the lid and wait for a stable dark panel. Unplug, wait a few seconds and reconnect. Check for one chime, continued desktop interaction, no new clamshell sleep in `pmset -g log`, and lock and brightness recovery on opening. Repeat starting on battery. A passing simulated test alone does not verify a physical reconnect.

在有人看护的通风桌面上，开启代播选项并重新启动桌面会话。接电合盖，等内屏稳定变暗后拔电，数秒后重新接电。检查是否只响一次、桌面交互是否继续、`pmset -g log` 是否新增合盖休眠记录。开盖确认锁屏、亮度和系统接电提示音恢复。再从电池供电开始测试。若程序异常退出，重新打开 LidDesk 会尝试恢复提示音偏好。如仍有待恢复记录，请用「恢复中断的会话」。模拟测试不能代替实机插拔。

## One physical trial · 一次实机测试

1. Save work, disconnect other displays and use a clean desktop on a supervised, ventilated desk. Start with the computer open. Never test inside a bag.
2. Run **LidDesk Check** first. Verify the open-lid baseline with an agent that already has permission to use this Mac. Use a single sleep utility for each trial. The observer itself provides no keep-awake behavior.
3. Test only a short closed interval. Ask the agent to use a fresh screenshot to read the digits after 30 seconds and to type and click. Never retrieve the code from a file, an accessibility tree or a script.
4. Reopen, check lock and brightness yourself, and inspect the new screenshot privately. Stop the session. If the screen stays dark, raise brightness and use Control–Command–Q. Check recovery before another attempt.
5. Save only the filtered result. Record failures, incomplete checks and differences between the first and second cycle. See [Compatibility](../Compatibility/) for submission instructions.

实机测试请先保存工作、断开额外屏幕、清理桌面上的隐私信息。先做开盖对照，再在有人看护的通风桌面短暂合盖。每次只用一种保活工具。满 30 秒后，让 Agent 只靠新截图、鼠标和键盘完成验证。开盖后亲自确认锁屏与亮度，私下核对截图并停止会话。恢复有异常时先处理，避免重复测试。公开分享前只保留已检查过的脱敏结果。
