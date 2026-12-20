# Contributing to LidDesk

English · [简体中文](#zh)

A failed test on a Mac we have never seen is a useful contribution. A code change is optional.

## Share a result

Use the [desktop test](README.md#verify) only on a supervised, ventilated desk with a non-sensitive test account. The desktop may stay unlocked behind the lid. Stay nearby and stop on any unexpected behavior. Check the lock and brightness yourself when reopening.

1. First try the same task with the lid open. If it fails, report that result separately.
2. Distinguish a running process from an agent that saw a fresh screen and entered the new number. The local checker alone cannot tell how the agent got the answer.
3. [Submit a compatibility report](https://github.com/wycheng-aq/LidDesk/issues/new?template=compatibility.md). Include failures and unknowns. A single successful run applies only to the tested setup and duration.

Keep screenshots, session IDs, codes, serial numbers, file paths and full logs private. Never post the raw output of `--status`.

## Propose a change

Explain what failed, how to reproduce it and how you tested your fix. Prefer one change per pull request. For session logic, include a simulated failure case. For UI work, check both languages and both appearances.

```sh
sh build.sh
python3 Tests/validate_bundle.py
python3 Tests/localization.py
sh Tests/appearance.sh
sh test.sh
```

These checks do not establish real closed-lid behavior. Avoid running live power tests without reading their instructions. Preserve manual stop, silent operation, recovery and the existing safety checks.

<a id="zh"></a>

## 参与开发

一条可复现的失败记录就很有价值。欢迎用中文提交。

- 先做[开盖与合盖对照](README.zh-CN.md#verify)。使用无私人资料的测试账号，在通风、有人照看的桌面进行。合盖时桌面可能仍然解锁。出现异常请停止，开盖后亲自确认锁屏和亮度。
- [提交兼容性记录](https://github.com/wycheng-aq/LidDesk/issues/new?template=compatibility.md)时，分清程序仍在运行、读到了新画面、输入成功、开盖恢复。无法判断就写未知。脚本本身无法证明 Agent 如何读到答案。
- 请勿公开截图、验证码、会话标识、序列号、私人路径、原始日志或完整状态输出。
- 提交代码时请写明复现步骤和验证方式。会话逻辑请补模拟失败用例，界面变更请检查中英文和深浅外观。上面的命令不能替代实机合盖测试。保留手动关闭、静默运行、异常恢复和保护逻辑。
