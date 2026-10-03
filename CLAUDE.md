# upomo

- DESIGN.md is the source of truth: decisions, architecture, settings schema and milestones. Work milestone by milestone, in order.
- Native Swift/SwiftUI only (iOS + macOS). Build on macOS with Xcode; generate the project with XcodeGen from `project.yml`.
- All logic lives in `Packages/UpomoCore` (no UI, no Apple-only frameworks where avoidable) and must be covered by `swift test`.
- Every user-facing behaviour must be a setting, and all settings must round-trip through the versioned JSON export/import.
- Milestones 1–5 must work on a free Apple ID (personal team): no FamilyControls, CloudKit or push entitlements until milestone 6.
