# Compatibility · 实机记录

One row per reported trial. A pass only covers the measured item on that setup.
**LidDesk Check** is an observer. Its presence does not identify what kept the Mac awake.
A question mark means unconfirmed, a dash means untested. The early M2 row comes from
the [historical 43-second observation](../README.md#verify) and predates structured reports.

每行只对应一次测试。问号表示未确认，横线表示未测。独立测试器无法确认是哪款软件在保活。
早期 M2 记录只保留此前已公开的事实。没有实测过的组合不列为支持。

| Trial | Model | macOS | Power | Time | Input | Display | Sampling | Lock | Brightness | Release |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| [LidDesk early](reports/historical-m2.json) | M2 | 26.5.2 | unknown | 43 s | Pass | ? | ? | ? | ? | ? |

## Add an observation · 参与

- Use the standalone check or LidDesk’s report view. Review **Save JSON** before sharing. It includes the model, versions, duration, power source, battery change and six checks.
- Open a [compatibility issue](https://github.com/wycheng-aq/LidDesk/issues/new?template=compatibility.md) with the result and describe the agent version, test mode and tool you ran. Include failures. Do not post raw logs or screenshots.
- Or add a reviewed report under `Compatibility/reports/` and run `python3 Compatibility/index.py`. Never commit simulated data here. A maintainer reviews submissions before merging.

在结果窗口存储 JSON，先检查内容，再选择通过 Issue 或 PR 提交。请注明 Agent、版本、使用方式和保活工具。
失败结果也有价值。不要贴原始日志、截图、设备序列号或会话标识。没有自动上传。
