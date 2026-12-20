# upomo: design

## Context

`upomo` is a minimal pomodoro app for **macOS and iPhone** that:
- shares one live timer between both devices,
- logs every cycle so it can be graphed,
- will gate or nudge phone use during focus (planned, not built yet).

App gating needs Apple's Screen Time APIs, so both apps are **native Swift/SwiftUI**. 

App gating and iCloud sync need a paid Apple Developer account, so work is split into two phases:
- **Free phase:** timer, Mac menu bar, iPhone app, local-network sync and stats.
- **Paid phase:** app gating and iCloud sync.

The app may go to the App Store later, so the design should avoid shortcuts that would fail Apple's review.

### Decisions
- **Everything is configurable, and all settings export and import as versioned JSON.** That way settings can be shared, customised, or kept as several profiles.
- **Timer lengths:** work 25, short break 5, long break 15 every 4 cycles. Long breaks can be turned off.
- **Starting phases:** manual by default. Auto-start for breaks and for work is configurable.
- **Idle nudge** (phase ended, next one not started):
  - +5 min: Mac menu bar and iPhone Dynamic Island / Lock Screen turn **yellow**.
  - +15 min: **one** normal banner.
  - Each step can be turned on or off and retimed. Obtrusive alerts (repeating, with sound) are available but off by default.
- **Reset after inactivity** (added 2026-10-07): if the timer is left alone for 3 h (configurable, can be off), the set resets to a fresh first focus block with no reminders. Finished blocks stay in history; the block in progress is saved as unfinished, not a pomodoro. Inactivity counts from the phase end (waiting), the pause, or the last button press for auto-started phases; a block the user started is never cut off.
- **Pause when you step away** (added 2026-10-17, Mac): if the Mac sees no keyboard or mouse input for 5 min (configurable, can be off) during a running work block, the timer pauses, **backdated to the last input** so the time away isn't counted. Breaks are not paused by default (configurable). Closing the lid or sleeping counts as stepping away from the moment of sleep, so the pause is applied on wake. The backdated pause never goes earlier than the last timer button press on any device, so resuming on the iPhone isn't undone by an idle Mac. The pause is automatic: it doesn't count as a button press for the inactivity reset, and it syncs like any other pause.
  - **Auto-resume** (off by default): the first keyboard or mouse input after an automatic pause resumes the timer. It never resumes a pause the user made.
  - Not done: iPhone motion detection. iOS only lets the app check motion history when it next runs, so it can't pause in the moment; the Mac signal covers the "stood up from the desk" case.
- **Phase end:** subtle by default (colour change plus soft chime/haptic, no banner). Configurable.
- **Gating modes (planned for the paid phase; only hold to stop works so far):**
  - Nudge: shield with "open for N min", bypasses logged.
  - Strict.
  - Strict + friction: **hold to stop**, with a configurable duration.
- **Gating during breaks:** off by default. Can be configured to use the same app list or a separate break list.
- **Offline:** an internet connection is the normal case, but the app must fully work offline.
  - Local-first: the timer, history and gating all work on-device.
  - Live state: the **most recent action wins** on sync. History is append-only, so nothing is lost.
  - Sync is experimental and off by default. Known problems: a pause or stop can be overwritten by the other device's later automatic update, and pairing is only checked by the device that receives the connection.
- **Mac:** menu bar only, no Dock icon. No Mac app blocking in v1.
- **iPhone:** use the Dynamic Island when present, otherwise the Lock Screen Live Activity.
- **Stats:** pomodoros per day, focus time per day/week, gating bypasses, streaks, time-of-day heatmap.

## Architecture

```
upomo/
  project.yml                 XcodeGen spec (text, diffable; `xcodegen` generates .xcodeproj)
  Packages/UpomoCore/         pure Swift package: all logic, no UI, unit-tested
    Sources/UpomoCore/
      Timer/TimerState.swift      phase, startedAt, duration, pausedAt, cycleIndex, updatedAt, updatedBy
      Timer/TimerEngine.swift     pure transitions: start/pause/resume/skip/stop/phaseEnded(now:)
      Settings/Settings.swift     Codable, schemaVersion, defaults
      Settings/SettingsIO.swift   export/import JSON, validation, version migration
      History/Session.swift       one record per finished block
      Stats/StatsAggregator.swift per-day counts, focus time, bypasses, streaks, hour heatmap
      Nudge/NudgePlanner.swift    given state + settings → timeline of nudge events (color, banner…)
      Sync/SyncMessage.swift      Codable envelope {state | sessions | settings?}
      Sync/Merge.swift            LWW for TimerState (updatedAt, deviceID tiebreak); union for sessions
    Tests/UpomoCoreTests/
  Apps/macOS/                 MenuBar app (LSUIElement), NSStatusItem for coloured title
  Apps/iOS/                   SwiftUI app
  Extensions/LiveActivity/    WidgetKit + ActivityKit: Lock Screen + Dynamic Island
  Extensions/Shield*/         (paid phase) ShieldConfiguration, ShieldAction, DeviceActivityMonitor
  Shared/                     SwiftUI views shared by both apps (TimerView, StatsView, SettingsView)
```

Key principles:
- **Timers are timestamps.** Each device computes `remaining = startedAt + duration − now`. Nothing ticks over the network.
- **Local-first.** Each device stores its profiles, current state and history as JSON files in Application Support (`FileStore` in UpomoCore). This replaced SwiftData during milestone 2: plain Codable files are covered by `swift test`, need no schema migrations beyond the settings one, and merge directly as arrays on sync. Sync goes through a `SyncTransport` protocol:
  - `MultipeerTransport` (free phase): Wi-Fi/Bluetooth, no internet needed.
  - `CloudKitTransport` (paid phase). Both can run at the same time.
- **Each device schedules its own alerts** (local notifications and Live Activity updates) from `NudgePlanner`. Alerts therefore work offline.
- **Yellow nudge without a server:**
  - iPhone: set the Live Activity `staleDate = phaseEnd + 5 min` and render yellow when `context.isStale`.
  - Mac: a timer in the app updates the `NSStatusItem` attributed title colour. `MenuBarExtra` labels render monochrome, so `NSStatusItem` is needed for this.

### Settings JSON (schema v1, sketch)
```json
{
  "schemaVersion": 1,
  "name": "Default",
  "durations": { "workMin": 25, "shortBreakMin": 5, "longBreakMin": 15, "longBreakEvery": 4, "longBreakEnabled": true },
  "autoStart": { "breaks": false, "work": false },
  "phaseEnd": { "color": true, "sound": "soft", "haptic": true, "banner": false },
  "idleNudge": [
    { "afterMin": 5,  "type": "color", "color": "#FFD60A" },
    { "afterMin": 15, "type": "banner", "repeat": false, "sound": false }
  ],
  "idlePause": { "enabled": true, "afterMin": 5, "duringBreaks": false, "autoResume": false },
  "gating": {
    "mode": "nudge",
    "bypassMinutes": 1,
    "holdToStopSeconds": 5,
    "duringBreaks": "off"
  }
}
```
- **Format details:**
  - Unknown keys are ignored.
  - Missing keys fall back to defaults.
  - `schemaVersion` drives migrations.
  - Blocked-app selections are opaque device tokens, so they are **not** exported, only the mode and options.
  - Sync options (on/off and the pairing code) are device-local and **not** exported: the code is a secret shared only between your own devices. Peers prove they know it with an HMAC of both device IDs; the code itself is never sent.
- **Import/export UI:** share sheet / `.fileExporter` / `.fileImporter`, plus a custom file type `.upomo.json`.
- **Profiles:** multiple named profiles, one active. The active profile syncs between devices.

## Milestones

**Free phase (no paid account):**
1. **Scaffold + core:**
   - `project.yml` and the `UpomoCore` package.
   - TimerEngine, Settings + IO, NudgePlanner, Merge and StatsAggregator, with unit tests (`swift test`).

2. **Mac menu bar app:**
   - Countdown in the menu bar; popover with Start/Pause/Skip/Stop (hold-to-stop when friction is on).
   - Local notifications and yellow idle colour.
   - Settings screen with profiles and JSON import/export.
3. **iPhone app:**
   - Same shared views.
   - Live Activity with countdown (`Text(timerInterval:)`), Dynamic Island, and yellow staleness nudge.
   - Haptics and local notifications.
4. **Local-network sync:**
   - MultipeerConnectivity transport with Bonjour service declarations and local network permission.
   - Merge on connect, live updates while both apps are active.
   - Limitation: if the iPhone app is backgrounded, it catches up when it is next opened.
5. **Stats:** Swift Charts covering all four stat types, read from the stored sessions.

**Paid phase (after buying the account):**
6. **Gating:**
   - FamilyControls authorization and `FamilyActivityPicker` (work list and optional break list).
   - `ManagedSettingsStore` shields.
   - ShieldConfiguration showing time left and cycle count.
   - ShieldAction extension: "open for N min" in nudge mode, logs a bypass.
   - DeviceActivityMonitor removes the shield at phase end even when the app isn't running.
   - Strict / strict + hold-to-stop.
7. **CloudKit sync:**
   - Private database: TimerState record and Session records.
   - Subscriptions send a push to the other device, so a session started on the Mac reaches the phone.
   - Spike: can the iPhone apply shields when woken by this push? Options are a Notification Service Extension, or a fallback banner "Focus started on Mac, tap to lock".
8. **App Store prep:**
   - Onboarding, Screen Time permission explanation, privacy manifest.
   - Request the Family Controls *distribution* entitlement from Apple.

## Known limitations (free phase)
- **iPhone in the background:** the app is suspended, so the subtle phase-end chime and haptic only play while it is open. The Live Activity keeps counting down and turns yellow on time (via `staleDate`); turning on "Banner notification" gives an audible alert. Auto-started phases advance in the Live Activity only when the app next runs.
- **Live Activity at phase end:** it shows `0:00` until the yellow nudge; the green "ready" highlight appears once the app has run after the phase ended.

- **iPhone Live Activity mirrored on the Mac** (investigated 2026-10-06): on macOS 26+, iPhone Live Activities appear in the Mac menu bar automatically (iPhone Mirroring / Continuity), so with sync on the Mac shows upomo's own icon *and* the phone's timer pill. ActivityKit has no API to keep an activity off the Mac (WWDC26 "Live Activities essentials" only covers `.supplementalActivityFamilies([.small])` for Watch/CarPlay), so this is left to the user:
  - Mac: System Settings → "Allow Live Activities from iPhone" off (affects all apps), or close the pill once — upomo keeps one activity across phases until Stop, so one dismissal lasts the session.
  - Not done: an upomo option to end the activity while synced with a Mac, because it would also hide it on the phone's Lock Screen. Revisit if Apple adds a per-activity Mac opt-out.

## Risks / verify early
- **Live Activity:** confirm it works on a free personal team, and that `isStale` re-renders without an app update (M3).
- **Multipeer:** behaviour when one app is backgrounded (M4).
- **Family Controls:** the entitlement needs the paid account. Distribution needs Apple approval, so file the request early in M6.
- **DeviceActivity:** 15-min minimum interval. For phases shorter than 15 min, keep the shield on until the app or extension next runs, and document this.
- **Clock skew:** both OSes sync time over NTP, so it is acceptable. Merge uses `updatedAt` plus a deviceID tiebreak.

## Verification
- `swift test` in `Packages/UpomoCore`, covering:
  - timer transitions, including pause and long-break cycling;
  - nudge timeline;
  - settings round-trip, migration and invalid input;
  - LWW merge and session union;
  - stats aggregation.
- **Mac:** run from Xcode. Check:
  - the countdown is in the menu bar;
  - with a 1-min test profile and the idle nudge set to 30s, the label turns yellow and then one banner appears;
  - an exported JSON file re-imports identically.
- **iPhone (device via free provisioning):** Live Activity countdown, Dynamic Island / Lock Screen yellow nudge, haptic on phase end.
- **Sync:**
  - Mac and iPhone on the same Wi-Fi: start on one, the other shows the same remaining time within a second.
  - Turn Wi-Fi off on both, act on each, reconnect: the latest action wins and both sessions appear in history.
- **Paid phase:**
  - Blocked app shows the shield during work, not during breaks by default.
  - "Open for 1 min" logs a bypass visible in stats.
  - Strict mode can't be bypassed; hold-to-stop works.
