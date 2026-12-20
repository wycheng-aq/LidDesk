<p align="center"><img src="assets/LidDesk.png" width="132" height="132" alt="A sunrise above a closed MacBook"></p>
<h1 align="center">LidDesk</h1>
<p align="center"><strong>Keep your MacBook desktop available to a GUI agent with the lid closed.</strong></p>
<p align="center">macOS 26 · Apple silicon · Experimental · <a href="README.zh-CN.md">简体中文</a></p>

A build can run in the background. A desktop agent also needs a screen it can read and click. LidDesk asks macOS to keep the built-in display rendering while it turns the backlight down to zero. It uses one Control Center toggle, with no external monitor, virtual display, admin helper or session timer.

> [!WARNING]
> **The desktop can stay unlocked behind the dark screen.** Use only on a trusted, ventilated desk under supervision. Never run it in a bag. Opening the lid requests a lock, which can be delayed or fail. Check the lock and brightness yourself. Stop LidDesk before moving your Mac.

<details>
<summary>Preview the status panel with simulated hardware</summary>
<p align="center"><img src="assets/en-active.png" width="420" alt="Preview the status panel with simulated hardware"></p>
</details>

## Try it locally

The build targets **Apple silicon MacBooks running macOS 26** with one built-in display. Disconnect external and virtual displays, quit other sleep utilities, save your work and turn up the screen brightness. LidDesk follows macOS language preferences and includes English and Simplified Chinese. To override the language for LidDesk, use **System Settings → General → Language & Region → Applications**. Quit and reopen the app after ending your session. Control Center uses the system language. Diagnostic JSON retains its original message values across languages.

Use the macOS 26 SDK, Swift, Clang and Python 3. The build uses Apple's command line tools and has no package dependencies. It signs the app locally with an ad hoc signature. There is no notarized download.

```sh
git clone https://github.com/wycheng-aq/LidDesk.git
cd LidDesk
sh build.sh
python3 Tests/validate_bundle.py
.build/LidDesk.app/Contents/MacOS/LidDesk --status
```

The last command only reads state. Look for `"preflight":"ok"` and `"pending":false` before starting. To install, copy `.build/LidDesk.app` into `~/Applications` and open it. **Opening the app starts a session** if checks pass. The separate LidDesk Switch app is optional.

## One switch, no countdown

1. **Enable.** Open Control Center → Edit Controls and add LidDesk. The sun over the horizon fills in when enabled. The indicator can lag. Check the menu bar → **Open LidDesk…** for **Ready to close** before closing the lid.
2. **Reopen.** LidDesk requests a lock, restores brightness and releases its power assertions. The switch can remain on while protection is paused. Unlock manually and wait for **Ready to close** before closing again.
3. **Stop.** Turn off the control, choose **End Session** or quit LidDesk. Closing the status window leaves the app running. Routine changes are silent.

Sessions stop at 30% battery or below, at a battery temperature of 40°C or above, or when macOS reports elevated thermal pressure. Invalid readings, a display change or a missing heartbeat can stop a session too. These checks cannot guarantee safe operation.

## Can the agent actually see the desktop?

LidDesk includes a small test that generates a fresh six-digit number **after 30 seconds with the lid closed**. It helps distinguish a working desktop from a stale screenshot.

| Step | What to check |
| --- | --- |
| Before closing | Open **Test Input…** and check that your agent can already interact with this window. LidDesk grants no permissions and does not run an agent. |
| Lid closed | Ask the agent to take a fresh screenshot, type the new code into that window and click **Verify**. Use only the screen, keyboard and mouse. |
| After unlocking | Check the agent's screenshot and the app's result. Run `python3 Tests/check_closed.py` to match the interaction to the most recent closed session. |

An earlier build passed a 43-second physical trial on one M2 MacBook with macOS 26.5.2. That result does not establish long-duration reliability or compatibility on other models. The continuous mode tests use simulated hardware.

## Recovery and development

If the screen stays dark, open the lid, raise brightness and press **Control–Command–Q** if the desktop is unlocked. Quit other sleep utilities. Use **Recover Interrupted Session…** in the menu bar if a recovery record remains. Restart the Mac if normal behavior does not return.

- `sh test.sh` runs isolated tests with a simulated device, including repeated lid cycles, manual stop, thermal limits and worker failures.
- `python3 Tests/validate_bundle.py` checks signatures, extension entitlements and intent metadata. The other live test scripts can change real power state. Read their headers before running them.
- [Device.m](Sources/Device.m) uses private brightness and lock APIs and an IOKit lid override. An OS update can break these calls. [Session.m](Sources/Session.m) handles checks and rollback. [Link.m](Sources/Link.m) supervises the worker. [Control.swift](Widget/Control.swift) implements the toggle.
- Recovery and test records live in `~/Library/Application Support/LidDesk/`. For [bug reports](https://github.com/wycheng-aq/LidDesk/issues), include the Mac model, macOS build, power source and exact failure. Omit personal screenshots, session identifiers and raw logs.
