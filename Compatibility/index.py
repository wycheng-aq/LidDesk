"""Review sanitized, explicitly contributed reports and render the static matrix."""
import argparse
import json
from pathlib import Path
import re

ROOT = Path(__file__).resolve().parent
CHECKS = ('input', 'display', 'samples', 'lock', 'brightness', 'release')
VALUES = {'pass':'Pass', 'failed':'Fail', 'skipped':'—', 'unknown':'?'}


def validate(row):
    fields = {'schema', 'tool', 'version', 'model', 'macOS', 'power', 'seconds', 'batteryDrop', 'checks'}
    if not isinstance(row, dict) or set(row) != fields or type(row['schema']) is not int or row['schema'] != 1:
        raise ValueError('Unexpected fields. Submit only the public JSON export.')
    if row['tool'] not in ('LidDesk', 'LidDesk Check'):
        raise ValueError('Unknown tool')
    if row['power'] not in ('ac', 'battery', 'mixed', 'unknown'):
        raise ValueError('Unknown power source')
    for name, pattern in [('model',r'(?:Mac(?:Book(?:Air|Pro)?)?\d+,\d+|M\d+|unknown)'),
                          ('macOS',r'\d{1,3}\.\d{1,3}(?:\.\d{1,3})?|unknown'),
                          ('version',r'\d{1,3}(?:\.\d{1,3}){1,2}|early|unknown|dev')]:
        if not isinstance(row[name], str) or not re.fullmatch(pattern, row[name]):
            raise ValueError('Invalid '+name)
    if type(row['seconds']) is not int or not 0 <= row['seconds'] <= 2147483647:
        raise ValueError('Invalid duration')
    loss = row['batteryDrop']
    if loss is not None and (type(loss) is not int or not -100 <= loss <= 100):
        raise ValueError('Invalid change in charge')
    c = row['checks']
    if not isinstance(c, dict) or set(c)!=set(CHECKS) or any(v not in VALUES for v in c.values()):
        raise ValueError('Unknown observation')
    if c['input']=='pass' and row['seconds']<30:
        raise ValueError('Cannot accept input earlier than 30 seconds')
    if row['tool']=='LidDesk Check' and any(c[k]!='skipped' for k in ('brightness','release')):
        raise ValueError('Observer cannot certify another app’s cleanup')
    return row


def render(folder):
    header = '''# Compatibility · 实机记录

One row per reported trial. A pass only covers the measured item on that setup.
**LidDesk Check** is an observer. Its presence does not identify what kept the Mac awake.
A question mark means unconfirmed, a dash means untested. The early M2 row comes from
the [historical 43-second observation](../README.md#verify) and predates structured reports.

每行只对应一次测试。问号表示未确认，横线表示未测。独立测试器无法确认是哪款软件在保活。
早期 M2 记录只保留此前已公开的事实。没有实测过的组合不列为支持。

| Trial | Model | macOS | Power | Time | Input | Display | Sampling | Lock | Brightness | Release |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
'''
    lines = []
    for path in sorted(folder.glob('*.json')):
        if not re.fullmatch(r'[a-z0-9-]{1,50}\.json',path.name):
            raise ValueError('Use a neutral filename such as trial-0001.json')
        r = validate(json.loads(path.read_text()))
        trial = '[{} {}](reports/{})'.format(r['tool'],r['version'],path.name)
        lines.append('| '+' | '.join([trial,r['model'],r['macOS'],r['power'],str(r['seconds'])+' s']+
                     [VALUES[r['checks'][k]] for k in CHECKS])+' |')
    return header+'\n'.join(lines)+'''

## Add an observation · 参与

- Use the standalone check or LidDesk’s report view. Review **Save JSON** before sharing. It includes the model, versions, duration, power source, battery change and six checks.
- Open a [compatibility issue](https://github.com/wycheng-aq/LidDesk/issues/new?template=compatibility.md) with the result and describe the agent version, test mode and tool you ran. Include failures. Do not post raw logs or screenshots.
- Or add a reviewed report under `Compatibility/reports/` and run `python3 Compatibility/index.py`. Never commit simulated data here. A maintainer reviews submissions before merging.

在结果窗口存储 JSON，先检查内容，再选择通过 Issue 或 PR 提交。请注明 Agent、版本、使用方式和保活工具。
失败结果也有价值。不要贴原始日志、截图、设备序列号或会话标识。没有自动上传。
'''


if __name__ == '__main__':
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--check',action='store_true')
    args=parser.parse_args()
    output=render(ROOT/'reports')
    target=ROOT/'README.md'
    if args.check:
        if output!=target.read_text():
            raise SystemExit('Regenerate with python3 Compatibility/index.py')
    else:
        target.write_text(output)
