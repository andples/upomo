# upomo

Universal pomodoro: a minimal, synced pomodoro timer for macOS (menu bar) and iPhone,
with session tracking and optional phone gating during focus.

See [DESIGN.md](DESIGN.md) for the full design and milestones.

## Building

Requires a Mac with Xcode and [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`).
Targets iOS 17 and macOS 14.

```sh
# Core logic and tests (works with just the Command Line Tools)
cd Packages/UpomoCore && swift test

# Generate the Xcode project (not checked in) and open it
xcodegen && open upomo.xcodeproj
```

For device builds, set your personal team under Signing & Capabilities for each target.
