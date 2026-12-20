# upomo

A minimal pomodoro timer for the Mac menu bar.

- Menu bar countdown that changes colour to show where you are in the cycle
- Pauses when you step away from the Mac
- Starts the cycle again after a few hours left alone
- Stats page with your history by hour, day and week
- Fully customisable, with settings saved as profiles and editable as a JSON file

An iPhone app, sync between your devices and blocking distracting apps during focus are in the
works.

## Keys

Press `⌃⌥P` in any app to open the timer menu. In the menu, `P` starts or pauses, `S` skips to the
next phase and `X` stops. All of these can be changed in Settings → Controls.

## Building

Requires macOS 14 or later, Xcode and [XcodeGen](https://github.com/yonaskolb/XcodeGen)
(`brew install xcodegen`).

```sh
xcodegen && open upomo.xcodeproj
```

To sign the apps, put your Apple team ID in `Config/Local.xcconfig`, which git ignores:

```
DEVELOPMENT_TEAM = ABCDE12345
```

A free Apple account works. You'll also want to change `bundleIdPrefix` in `project.yml` to your
own.

The timer logic is in `Packages/UpomoCore`, and its tests run with `swift test` in that folder.
`Samples/test-1min.upomo.json` is a profile with one-minute phases, for trying things out quickly.
[DESIGN.md](DESIGN.md) has the design and the plans.

*The theme can be customised with [utheme](https://github.com/andples/utheme).*
