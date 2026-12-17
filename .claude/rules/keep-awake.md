---
paths:
  - "server/awake.ts"
  - "server/awakehold.ts"
  - "server/awakelease.ts"
  - "electron/computeragent.cjs"
---

`server/awake.ts`: keep awake while a task is in Working (plus server sessions / tool leases from `server/awakelease.ts`).
- **macOS**: unchanged — `pmset disablesleep 1` (lid closed too), sharing `~/.claude/awake` markers with `kit/hooks/lid-awake.sh`; needs the one-time sudoers rule (`sudoersReady()` / `sudoersCommand()`).
- **Linux**: holder process in `server/awakehold.ts` (`systemd-inhibit --what=sleep:idle:handle-lid-switch --mode=block cat`, lid closed too). Works out of the box in an active desktop session; headless/systemd setups need the one-time polkit rule (`polkitCommand()`).
- **Windows**: holder process in `server/awakehold.ts` (Windows PowerShell calling `SetThreadExecutionState(ES_CONTINUOUS | ES_SYSTEM_REQUIRED)` and blocking on stdin). No admin setup needed; closing the lid still follows the Windows power plan (`lidHeld` is `false`, so UI copy omits "lid closed too").
- Both holder processes read stdin until EOF, so a crash or kill always closes the pipe and releases the sleep lock.
- **Desktop app paired to a server** (`electron/computeragent.cjs` + `electron/main.cjs`): uses Electron `powerSaveBlocker.start('prevent-app-suspension')` via `onBusy` while commands, sessions, or leased tool processes (`isToolSpawn`, 60 s lease) run on Windows or Linux.
