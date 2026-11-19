import AppKit
import Observation
import SwiftUI
import UpomoCore

/// A utheme palette, as read from the active generation.
struct Palette {
    let values: [String: String]
    let mode: String
    let generation: String

    var isDark: Bool { mode == "dark" }
    func hex(_ key: String) -> String? { values[key] }
}

/// The colours the app draws with: utheme's while `settings.display.theme` is `.utheme` and a
/// generation is current, otherwise `nil` (the system's own colours, as without utheme).
@MainActor
@Observable
final class ThemeStore {
    private(set) var colors: ThemeColors?
    /// Called after `colors` changes, for the AppKit side (window and popover appearance).
    @ObservationIgnored var onChange: ((ThemeColors?) -> Void)?
    @ObservationIgnored private var follower: ThemeFollower?

    /// Starts or stops following utheme to match the setting. Cheap to call often.
    func update(_ theme: UpomoSettings.Theme) {
        if theme == .utheme, follower == nil {
            let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
            let f = ThemeFollower(app: "upomo", version: version)
            f.onChange = { [weak self] palette in self?.set(palette.flatMap(ThemeColors.init(palette:))) }
            follower = f
            f.start()
        } else if theme != .utheme, let f = follower {
            // Another theme: ignore utheme completely, heartbeat included.
            f.stop()
            follower = nil
            set(nil)
        }
    }

    func stop() {
        follower?.stop()
    }

    private func set(_ colors: ThemeColors?) {
        guard colors != self.colors else { return }
        self.colors = colors
        onChange?(colors)
    }
}

/// Hosts a SwiftUI root in the current theme, redrawing when it changes.
struct ThemedRoot<Content: View>: View {
    let theme: ThemeStore
    @ViewBuilder let content: Content

    var body: some View {
        content.themed(theme.colors)
    }
}

extension NSAppearance {
    /// Light or dark to match the theme; `nil` follows the system as usual.
    static func matching(_ colors: ThemeColors?) -> NSAppearance? {
        colors.flatMap { NSAppearance(named: $0.isDark ? .darkAqua : .aqua) }
    }
}

extension ThemeColors {
    init?(palette p: Palette) {
        func color(_ key: String) -> NSColor? { p.hex(key).flatMap(NSColor.init(hex:)) }
        guard let bg = color("background"), let fg = color("foreground"), let muted = color("muted"),
              let accent = color("accent"), let red = color("red"), let green = color("green"),
              let yellow = color("yellow") else { return nil }
        self.init(
            isDark: p.isDark,
            background: Color(nsColor: bg),
            foreground: Color(nsColor: fg),
            muted: Color(nsColor: muted),
            accent: Color(nsColor: accent),
            red: Color(nsColor: red),
            green: Color(nsColor: green),
            yellow: Color(nsColor: yellow),
            ramp: [0.2, 0.33, 0.46, 0.6, 0.73, 0.86, 1].map { Color(nsColor: bg.mixed(with: accent, $0)) },
            empty: Color(nsColor: bg.mixed(with: fg, 0.08))
        )
    }
}

extension NSColor {
    /// Per sRGB channel, `self·(1−t) + other·t`.
    fileprivate func mixed(with other: NSColor, _ t: CGFloat) -> NSColor {
        guard let a = usingColorSpace(.sRGB), let b = other.usingColorSpace(.sRGB) else { return self }
        return NSColor(srgbRed: a.redComponent * (1 - t) + b.redComponent * t,
                       green: a.greenComponent * (1 - t) + b.greenComponent * t,
                       blue: a.blueComponent * (1 - t) + b.blueComponent * t, alpha: 1)
    }
}

/// Follows utheme live, per its client protocol v1 (utheme/docs/CLIENT-PROTOCOL.md): read
/// palette.json from the resolved `current`, notice switches within a second, and report what's
/// on screen with a heartbeat file. upomo never writes anywhere else in utheme.
///
/// upomo is sandboxed: it reaches these folders through the temporary-exception entitlements in
/// project.yml, and finds them from the real home folder, not the sandbox container.
@MainActor
final class ThemeFollower {
    /// nil means "no utheme": use the system's colours.
    var onChange: ((Palette?) -> Void)?

    private let app: String
    private let version: String
    private let dataDir: URL
    private let current: URL
    private let clientsDir: URL
    private var lastTarget: String?? = .none   // .none = never checked
    private var applied: String?
    private var timer: Timer?
    private var source: DispatchSourceFileSystemObject?
    private var pending: DispatchWorkItem?

    private static let needs = ["background", "foreground", "accent", "muted", "red", "green", "yellow"]

    init(app: String, version: String) {
        self.app = app
        self.version = version
        let env = ProcessInfo.processInfo.environment["UTHEME_HOME"]
        let root = (env?.isEmpty == false) ? URL(fileURLWithPath: env!) : Self.realHome
        dataDir = root.appendingPathComponent(".local/share/utheme", isDirectory: true)
        current = dataDir.appendingPathComponent("current")
        clientsDir = root.appendingPathComponent(".local/state/utheme/clients", isDirectory: true)
    }

    /// The user's home folder. In the sandbox `homeDirectoryForCurrentUser` is the container.
    private static var realHome: URL {
        if let pw = getpwuid(getuid()), let dir = pw.pointee.pw_dir {
            return URL(fileURLWithPath: String(cString: dir), isDirectory: true)
        }
        return FileManager.default.homeDirectoryForCurrentUser
    }

    private var heartbeat: URL { clientsDir.appendingPathComponent("\(app)-\(getpid()).json") }

    func start() {
        check()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.check() }
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        pending?.cancel()
        source?.cancel()
        source = nil
        removeHeartbeat()
    }

    private func watch() {
        guard source == nil else { return }
        let fd = Darwin.open(dataDir.path, O_EVTONLY)
        guard fd >= 0 else { return }
        let s = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: [.write, .rename, .delete],
                                                          queue: .main)
        s.setEventHandler { [weak self, weak s] in
            MainActor.assumeIsolated {
                guard let self else { return }
                if let s, !s.data.intersection([.rename, .delete]).isEmpty {
                    s.cancel()
                    self.source = nil   // the folder itself went away; the 1 s poll re-watches
                }
                self.check()
            }
        }
        s.setCancelHandler { Darwin.close(fd) }
        s.resume()
        source = s
    }

    private func resolvedTarget() -> String? {
        guard let p = realpath(current.path, nil) else { return nil }
        defer { free(p) }
        return String(cString: p)
    }

    private func check() {
        watch()
        let target = resolvedTarget()
        if case .some(let last) = lastTarget, last == target { return }
        lastTarget = .some(target)
        pending?.cancel()
        let w = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated { self?.load(target) }
        }
        pending = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05, execute: w)
    }

    private func load(_ target: String?) {
        guard let target else {
            // utheme not installed, or uninstalled: our own colours, no heartbeat.
            removeHeartbeat()
            applied = nil
            onChange?(nil)
            return
        }
        let dir = URL(fileURLWithPath: target, isDirectory: true)
        do {
            let raw = try JSONSerialization.jsonObject(with: Data(contentsOf: dir.appendingPathComponent("palette.json")))
            guard let obj = raw as? [String: Any] else { throw Failure("palette.json unreadable") }
            var values: [String: String] = [:]
            for (k, v) in obj { if let s = v as? String { values[k] = s.lowercased() } }
            for k in Self.needs where NSColor(hex: values[k] ?? "") == nil {
                throw Failure("palette.json has no \(k)")
            }
            let meta = (try? JSONSerialization.jsonObject(with: Data(contentsOf: dir.appendingPathComponent("theme.json"))))
                as? [String: Any] ?? [:]
            let generation = (meta["generation"] as? String) ?? dir.lastPathComponent
            let mode = (meta["mode"] as? String) ?? values["mode"] ?? "dark"
            applied = generation
            onChange?(Palette(values: values, mode: mode, generation: generation))
            writeHeartbeat(error: nil)
        } catch {
            // Keep the colours we have (or fall back if we never had any).
            if applied == nil { onChange?(nil) }
            writeHeartbeat(error: (error as? Failure)?.message ?? "palette.json unreadable")
        }
    }

    private func writeHeartbeat(error: String?) {
        var obj: [String: Any] = ["protocol": 1, "app": app, "version": version, "pid": Int(getpid()),
                                  "generation": applied ?? NSNull()]
        if let error { obj["error"] = error }
        guard let data = try? JSONSerialization.data(withJSONObject: obj, options: [.sortedKeys]) else { return }
        try? FileManager.default.createDirectory(at: clientsDir, withIntermediateDirectories: true)
        let tmp = clientsDir.appendingPathComponent(heartbeat.lastPathComponent + ".tmp")
        do {
            try data.write(to: tmp)
            Darwin.rename(tmp.path, heartbeat.path)
        } catch {}
    }

    private func removeHeartbeat() {
        try? FileManager.default.removeItem(at: heartbeat)
    }

    private struct Failure: Error {
        let message: String
        init(_ m: String) { message = m }
    }
}
