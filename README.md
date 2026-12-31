<p align="center"><img src="assets/LidDesk.png" width="132" height="132" alt="A sunrise above a closed MacBook"></p>
<h1 align="center">LidDesk</h1>
<p align="center"><strong>Close the lid. Can your agent still click?</strong></p>
<p align="center">macOS 26 / 27 · Apple silicon · v0.10.6 · Experimental<br>English · <a href="README.zh-CN.md">简体中文</a></p>
<p align="center"><a href="https://github.com/wycheng-aq">wycheng</a> · <a href="https://github.com/wycheng-aq/LidDesk">Repository</a> · <a href="LICENSE">MIT</a> · <a href="CONTRIBUTING.md">Contribute</a></p>

**LidDesk keeps the MacBook desktop available to screen-based agents with the lid closed.** Turn it on in Control Center. The backlight goes dark while the desktop keeps rendering. No external monitor or admin password. The timer is off by default.

Try it with an agent that can already use your Mac. After the lid has been closed for 30 seconds, LidDesk reveals a new six-digit code. Can your agent read it, type it back and click **Verify**? [Run the test](#verify).

> [!WARNING]
> **The desktop can stay unlocked behind the dark screen.** Use only on a trusted, ventilated desk under supervision. Never run it in a bag. Opening the lid requests a lock, which can be delayed or fail. Check the lock and brightness yourself. Stop LidDesk before moving your Mac.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="assets/en-dark.png">
    <img src="assets/en-light.png" width="380" alt="LidDesk status panel with simulated data">
  </picture><br>
  <sub>LidDesk status panel with simulated data · <a href="assets/en-light.png">Light</a> / <a href="assets/en-dark.png">Dark</a></sub>
</p>

## Keep just the work you choose awake

Opening the app starts a continuous manual session by default. No routine pop-ups or countdown. Open **Modules & History** from the menu bar to change the behavior.

| Goal | Try this |
| --- | --- |
| Keep a GUI agent working | Choose **Desktop**, then [verify input](#verify) |
| Build or export behind a lock | **Background** requests a lock on close and lets the screen sleep |
| Work with the lid up | **Lid open** prevents idle system sleep and ends at lid close |
| Release after a job | [Run a command, watch a PID, or connect local Codex and Claude Code hooks](Agent/) |
| Start on a condition | AC, a remote terminal login, an app, Wi-Fi on AC, daily hours, or an external volume |
| Limit power use and inspect stops | Set a battery budget, require AC or add a timer. Check or clear the local timeline |
| Act on lid changes | Optional chime, mute on supported outputs, or a named Shortcut |
| Check from your phone | [Temporary read-only view](Agent/), explicitly started and paired |

<p align="center">
  <img src="assets/modules-en.png" width="456" alt="Session and power limits">
  <img src="assets/phone-en.png" width="166" alt="Simulated read-only phone status">
  <br><sub>Simulated data · <a href="Docs/Modules.md">Scope and limits across 33 public use cases</a></sub>
</p>

Changes to session controls and lid actions apply to the next session. Automation is off at launch. Any selected trigger can match. A manual stop or safety stop disarms it. **After release, macOS decides when to sleep.**

## Test any setup

Build just the observer with `sh Check/build.sh` and open `.build/LidDesk Check.app`. You can leave the main app closed and use a different sleep utility. The observer never prevents sleep, captures the screen, types, or changes brightness. Use a clean test desktop and follow the [open and closed trials](#verify).

Choose **View Report** in either app to save a PNG, Markdown or JSON. A correct entry cannot prove how the number was read or guarantee an uninterrupted night. The observer leaves other tools’ cleanup ungraded. Add successes and failures to the [compatibility matrix](Compatibility/).

## Try it locally

The build targets **Apple silicon MacBooks running macOS 26 or 27** with one built-in display. Disconnect external and virtual displays, quit other sleep utilities, save your work and turn up the screen brightness.

Use the macOS 26 or 27 SDK, Swift, Clang and Python 3. The build uses Apple's command line tools and has no package dependencies. It signs the app locally with an ad hoc signature. There is no notarized download.

```sh
git clone https://github.com/wycheng-aq/LidDesk.git
cd LidDesk
sh build.sh
python3 Tests/validate_bundle.py
./bin/liddesk doctor
```

The last command only reads state. With other sessions off, look for `"canStart":true` before starting. To install, copy `.build/LidDesk.app` into `~/Applications` and open it. **Opening the app starts a session** if checks pass. The separate LidDesk Switch app is optional.

**Upgrading an existing install** — Stop the session, quit LidDesk and replace the app in the same location. If the Control Center switch flips back, check the main window before closing the lid. macOS can keep an extension running from a previous copy. Save your work, sign out and sign back in if needed. Test on, off and on again with the lid open.

## One switch, no countdown

1. **Enable.** Open Control Center → Edit Controls and add LidDesk. The sun over the horizon fills in when enabled. The indicator can lag. Check the menu bar → **Open LidDesk…** for **Ready to close** before closing the lid.
2. **Reopen.** LidDesk requests a lock, restores brightness and releases its power assertions. The switch can remain on while protection is paused. Unlock manually and wait for **Ready to close** before closing again.
3. **Stop.** Turn off the control, choose **End Session** or quit LidDesk. Closing the status window leaves the app running. Routine changes are silent.

Power changes preserve the manual session deadline. AC-only sessions, battery limits and power-based automation still apply. If macOS forces sleep, LidDesk can pause after confirming the lock and resume when you open the lid and unlock.

**Sleep on charger reconnect.** On some Macs the system charging sound service can release lid protection while closed. In **Modules & History → Actions**, enable **Let LidDesk play the charging sound while closed**, save and restart the session. This opt-in workaround temporarily disables the current user's PowerChime agent while closed and plays its built-in sound directly on a stable AC connection. It respects mute on close and an already disabled chime. Opening the lid or ending the session restores the original preference. Other sleep triggers remain possible. [Test and recovery details](Docs/Verification.md#charging-sound)

Sessions stop at 30% battery or below without confirmed external power, at a battery temperature of 40°C or above, or when macOS reports elevated thermal pressure. Invalid readings, a display change or a missing heartbeat can stop a session too. These checks cannot guarantee safe operation.

## Appearance and language

Choose **Appearance → System, Light or Dark** from the menu bar, or use the picker at the bottom of the status panel. The setting applies to all app windows immediately and persists across launches.

LidDesk follows macOS language preferences and includes English and Simplified Chinese. To override the language for LidDesk, use **System Settings → General → Language & Region → Applications**. Quit and reopen the app after ending your session. Control Center uses the system language. Diagnostic JSON retains its original message values across languages.

<a id="verify"></a>

## Can the agent actually see the desktop?

LidDesk includes a small test that generates a fresh six-digit number **after 30 seconds with the lid closed**. It helps distinguish a working desktop from a stale screenshot.

| Step | What to check |
| --- | --- |
| Before closing | Open **Test Input…** and check that your agent can already interact with this window. LidDesk grants no permissions and does not run an agent. |
| Lid closed | Ask the agent to take a fresh screenshot, type the new code into that window and click **Verify**. Use only the screen, keyboard and mouse. |
| After unlocking | Check the agent's screenshot and the app's result. Run `python3 Tests/check_closed.py` to match the interaction to the most recent closed session. |

On macOS 27.2, the startup checks and a three-second open-lid session passed on one MacBook. Closed-lid input and reopening on macOS 27 remain unverified.

An earlier build passed a 43-second physical trial on one M2 MacBook with macOS 26.5.2. That result does not establish long-duration reliability or compatibility on other models. The continuous mode tests use simulated hardware.

## Recovery and development

If the screen stays dark, open the lid, raise brightness and press **Control–Command–Q** if the desktop is unlocked. Quit other sleep utilities. Use **Recover Interrupted Session…** in the menu bar if a recovery record remains. Restart the Mac if normal behavior does not return.

- After building, run `python3 Tests/localization.py` and `sh Tests/appearance.sh` to check both languages and render previews with simulated data.
- [Test coverage and limits](Docs/Verification.md)
- `sh Tests/verify.sh` builds and runs the full simulated suite, including 100 synthetic task traces and a loopback HTTPS test. It neither controls the real lid nor installs hooks.
- `sh test.sh` runs isolated tests with a simulated device, including repeated lid cycles, manual stop, thermal limits and worker failures.
- `python3 Tests/validate_bundle.py` checks signatures, extension entitlements and intent metadata. The other live test scripts can change real power state. Read their headers before running them.
- [Device.m](Sources/Device.m) uses private brightness and lock APIs and an IOKit lid override. An OS update can break these calls. [Session.m](Sources/Session.m) handles checks and rollback. [Link.m](Sources/Link.m) supervises the worker. [Control.swift](Widget/Control.swift) implements the toggle.
- Recovery and test records live in `~/Library/Application Support/LidDesk/`. For [bug reports](https://github.com/wycheng-aq/LidDesk/issues), include the Mac model, macOS build, power source and exact failure. Omit personal screenshots, session identifiers and raw logs.

## License and credit

Released under the [MIT License](LICENSE). Keep the copyright and permission notice. A visible link to [LidDesk](https://github.com/wycheng-aq/LidDesk) and [wycheng](https://github.com/wycheng-aq) is welcome and entirely optional.
