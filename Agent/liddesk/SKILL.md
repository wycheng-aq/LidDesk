---
name: liddesk
description: Use LidDesk on a MacBook to check closed-lid readiness, hold a local job awake by request, or inspect the most recent interaction test. Skip cloud-only work.
---

Use the installed `liddesk` command, or `~/Applications/LidDesk.app/Contents/Resources/liddesk/liddesk` when outside PATH. Run `status` before changing anything. If unavailable, explain the missing installation or active session. Never edit global sleep settings or sign in for the user.

Only start a hold if the user wants the Mac kept awake, on a supervised, ventilated desk. Keep the computer out of a bag. Use `background` for ordinary commands. It requests a lock on close. Use `desktop` only if an active graphical desktop is required and the user understands the Mac can remain unlocked behind the lid. `open` ends at lid close.

- For one command, use `liddesk run --mode background -- command arg ...`. Preserve the original arguments and exit code.
- For several steps, use `liddesk acquire --mode background --seconds 1800` or MCP `liddesk_acquire`. Save its lease privately and release just that lease in a finally path using `liddesk release LEASE` or the same MCP server. If the mode conflicts, leave the existing session untouched. Never restart a cancelled hold automatically.
- Do not call `stop` for ordinary cleanup. It cancels all tasks and automation. Use it only when the user requests that outcome.
- Check `ready`, mode, and recovery status before reporting success. A released hold permits normal sleep. It does not prove sleep.
- For the six-digit test, use a fresh screenshot after lid closure, the keyboard and mouse only. Do not read the code through the accessibility tree, files, or shell. Run `report` after reopening and compare observations privately. Share only the requested result. Avoid disclosing local tokens, logs, personal screenshots or paths.
