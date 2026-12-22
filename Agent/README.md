# Local jobs & agent integrations · 本机任务与 Agent 接入

[English](#en) · [简体中文](#zh) · [Skill](liddesk/SKILL.md) · [Modules](../Docs/Modules.md)

<a id="en"></a>

## Quick start

Build LidDesk and use `./bin/liddesk` from the checkout. If you run the installed app, use its own launcher below. The launcher resolves symlinks and needs Apple’s Command Line Tools with Python 3.9 or later. Pick **Modules & History → Tasks → Setup guide** to get the command for the current copy. Keep only one copy running.

```sh
LD="$HOME/Applications/LidDesk.app/Contents/Resources/liddesk/liddesk"
"$LD" doctor
"$LD" status
```

`doctor` reads the hardware and recovery journal without launching the GUI. `canStart` covers the basic hardware checks, not optional limits. A running session normally has a journal. `status` reads the running host. Check `ready` and `mode` before closing the lid. An offline host does not certify a clean recovery. Never share raw `--status` output from the internal executable.

### Choose what owns the session

| Goal | Command |
| --- | --- |
| Run one command, return the child exit code | `"$LD" run --mode background -- /bin/sleep 20` |
| Watch an existing process from your account | `"$LD" watch 12345` with the actual PID |
| Request up to 30 minutes for several steps | `"$LD" acquire --seconds 1800` |
| Release the returned private handle | `"$LD" release "$LEASE"` after assigning the returned lease locally |
| Start manually, on AC, for at most one hour | `"$LD" start --mode background --ac-only --minutes 60` |
| Allow a manual session to end with tracked jobs | `"$LD" follow` |
| Stop all holds and disarm automation | `"$LD" stop` |
| Inspect local history or a filtered trial report | `"$LD" timeline` or `"$LD" report` |

- **Desktop** can keep an unlocked account accessible with the lid down. **Background** requests a lock on close and lets the screen sleep. **Open** ends when the lid closes. Use only on a supervised, ventilated desk. Stop before moving the Mac.
- `start` uses the saved session settings unless overridden. Optional arguments are `--minutes 0..1440`, `--idle 0..1440` in minutes, `--budget 0..70` percentage points and `--ac-only`. Zero disables an optional limit. Without confirmed external power, sessions require more than 30% charge. An explicit battery budget keeps its 30% minimum threshold even on AC. The 40°C battery cutoff and thermal checks always apply.
- `run`, `watch` and `acquire` share an existing mode when unspecified. Without a session, they start a background hold. An explicit mode conflict fails. Use `--seconds 1..14400` to bound a hold. The defaults are four hours for `run` and `watch`, 30 minutes for `acquire`. Existing limits can end the hold earlier. A command may keep running under normal power management after a hold ends.
- `watch` follows one kernel process exit without reading its arguments or sending it signals. It cannot track a replacement process or a daemon it spawns. `run` forwards interrupt and termination signals to its own child. A disappeared wrapper or MCP server stops renewing after 45 seconds at most. A plain CLI `acquire` lasts until release or its own limit.
- A task releasing its own hold leaves a manual session and other active holds alone. LidDesk releases its own assertions. Actual sleep depends on macOS and other processes.

### Connect local events

Run `"$LD" config codex` or `"$LD" config claude`. This prints a JSON fragment. Back up the target, review it, and merge only the new handlers into an existing hooks map. Use one configuration layer to avoid duplicate events. A client may require a trust review. Check your installed version against the [local Codex documentation](https://developers.openai.com/codex/hooks/) or [Claude Code hook reference](https://code.claude.com/docs/en/hooks). Cloud-only sessions and clients without local command hooks are outside this adapter.

1. Local Codex commonly uses `~/.codex/hooks.json` or `$CODEX_HOME/hooks.json`. Claude Code can use `~/.claude/settings.json`.
2. In **Tasks**, enable event input and save. Leave LidDesk running. Test one harmless request and check the task list before enabling any automatic action.
3. Choose **Finish with tasks** for the current session. For future automatic starts, turn on **Hold while agents work**, save, stop the current session, and enable automation on **Triggers**. All configured triggers are combined with OR. Automation is disarmed at launch, on manual stop and after a safety stop.
4. End events start a 120-second grace period when following hooks. New work cancels it. Waiting for input expires after 15 minutes. Silence for 30 minutes changes a working task to unknown, followed by a five-minute grace period before loss of signal. Continuous tasks expire after four hours. An expired or missing event is not proof of completion. Signals without a turn ID cannot reliably distinguish late turns.
5. To disconnect, disarm automation, disable event input, save, and remove only the corresponding handlers. No adapter is installed by the build.

The handler processes up to 1 MiB of local input in memory and sends a small allowlisted event with hashed identifiers. It never opens a transcript, changes approvals or starts the app. The app keeps the task identifiers in memory. Local preferences can contain names you chose for networks, applications, drives and shortcuts. History stores up to 150 time, source, transition, reason and battery records. Turn history off and save to clear it. Recovery records and the latest trial are separate.

### MCP and Skill

`"$LD" config mcp` prints a JSON stdio example. Use its absolute command and the argument `mcp` in a TOML client's server configuration. [The local Skill](liddesk/SKILL.md) describes safe use. Neither is enabled by default.

| Tool | Effect |
| --- | --- |
| `liddesk_status` | Read current status and anonymized task rows |
| `liddesk_report` | Read the last filtered report |
| `liddesk_acquire` | Request one hold, default background and 1800 seconds |
| `liddesk_release` | Release a handle owned by this server process |

Only connect clients you trust. Same-user local software can invoke the installed launcher. The Unix socket checks the calling executable path and user to reduce cross-talk between copies. It does not isolate other programs running as you. The MCP service exposes no arbitrary shell tool, global stop or remote transport.

### Temporary phone view

```sh
"$LD" phone --bind 192.168.1.23 --minutes 15
```

Substitute the Mac’s private IPv4 address. Use only a trusted network. Verify the full SHA-256 certificate fingerprint against Terminal **before** entering the one-time code on one phone. Stop if verification is unavailable. Never install a root certificate or profile. macOS may ask about local network access. The listener runs in the foreground for 1–60 minutes or until **Control-C**. Six incorrect guesses exhaust pairing.

The page returns session state, lid, power and counts only. A short-lived HTTPS cookie is tied to the paired address. A network change requires a new session. The page has no command endpoint. Only loopback browser tests have been run so far.

<a id="zh"></a>

## 中文接入指南

推荐从「模块与记录 → 任务 → 接入指南」打开内置中文页，命令会匹配当前安装位置。源代码编译后可用 `./bin/liddesk`，安装版请直接使用它自带的命令。不要同时运行两份。

```sh
LD="$HOME/Applications/LidDesk.app/Contents/Resources/liddesk/liddesk"
"$LD" doctor
"$LD" status
```

- **自检**　`doctor` 只读设备与恢复记录，`canStart` 表示基础条件。已开启会话时正常存在恢复记录，使用 `status` 核对 `ready` 和 `mode`。请勿公开主程序内部的原始 `--status` 输出。
- **保活范围**　`desktop` 适合图形交互，账户可能保持解锁。`background` 合盖请求锁屏，允许显示器休眠。`open` 合盖就结束。请在有人照看的通风桌面使用，移动电脑前先停止。
- **一项任务**　`"$LD" run --mode background -- /bin/sleep 20` 保留子命令的退出码。`"$LD" watch 12345` 跟随当前用户的已有进程，替换成实际进程号。取消跟随不发送信号给该进程。它只跟踪这一个进程，不能自动跟随派生进程。
- **多步任务**　`"$LD" acquire --seconds 1800` 返回私有句柄，结束后使用 `"$LD" release "$LEASE"` 释放它。省略模式时沿用现有会话，没有会话时默认后台模式。命令和进程跟随默认最长 4 小时，直接申请默认 30 分钟。会话限制和保护条件始终优先。
- **手动模式**　`"$LD" start` 使用保存的设置。可选 `--mode`、`--ac-only`、`--minutes 0..1440`、`--idle 0..1440`、`--budget 0..70`。0 表示不设该项限制。调用 `follow` 可以改为跟随当前任务，调用 `stop` 会停止全部保活并关闭自动化。
- **任务接入**　`"$LD" config codex` 或 `"$LD" config claude` 打印 JSON 片段。备份后只合并相应条目。本地 [Codex](https://developers.openai.com/codex/hooks/) 通常使用 `~/.codex/hooks.json`，[Claude Code](https://code.claude.com/docs/en/hooks) 可用 `~/.claude/settings.json`。在「任务」页勾选读取事件并保存。确认你的客户端能上报，再选择「跟随当前任务」，或打开「任务运行时自动保活」，保存、停止当前会话，再到「条件」开启自动化。满足任一已选条件即可触发。
- **退出时机**　事件任务全部结束后观察 120 秒。新任务取消倒计时。等待输入上限 15 分钟，30 分钟无信号变为未知，再过 5 分钟按失联处理。单项连续跟踪上限 4 小时。没有回合标识时，迟到的事件可能无法区分。手动关闭或触发保护会停用自动化。释放保活无法保证电脑立即休眠。
- **隐私与移除**　接入器在内存里处理事件，只转交事件类型、来源和散列标识。它不读对话记录，不审批操作。停用时关闭自动化、取消读取并保存，只移除对应的配置条目。偏好设置会留存你填写的名称。时间线最多 150 条，不包含提示词、文件路径或任务标识。关闭并保存会清空时间线。恢复和上次测试记录单独保留。
- **MCP 与 Skill**　`"$LD" config mcp` 输出 stdio 接入示例。工具只提供状态、报告、申请和释放本进程持有的请求。默认后台模式 30 分钟。只连接可信客户端。[Skill](liddesk/SKILL.md) 可选。构建不会修改你的客户端。
- **手机查看**　将上方示例里的 IP 换为本机可信私网地址，输入 `"$LD" phone --bind 192.168.1.23 --minutes 15`。**先核对完整证书指纹**再输入一次性配对码，无法核对时请停止，不要安装根证书。六次失败后停止配对，限一台手机，可用 1–60 分钟，按 Control-C 提前结束。只显示设备状态和任务计数，没有远程控制入口。当前只通过本机回环测试。
