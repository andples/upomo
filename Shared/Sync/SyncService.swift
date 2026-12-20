import Foundation
import Observation
import OSLog
import UpomoCore
#if canImport(UIKit)
import UIKit
#endif

private let log = Logger(subsystem: "dev.andples.upomo", category: "sync")

/// Keeps this device's timer, active profile and history in step with nearby devices:
/// a full exchange when a peer connects, then live updates after every change.
///
/// Sync options are device-local (UserDefaults), not part of exported profiles, because the
/// pairing code is a secret shared only between your own devices.
@MainActor
@Observable
final class SyncService {
    private(set) var connectedPeers: [String] = []

    var isEnabled: Bool {
        didSet {
            UserDefaults.standard.set(isEnabled, forKey: Keys.enabled)
            restart()
        }
    }

    var pairingCode: String {
        didSet {
            UserDefaults.standard.set(pairingCode, forKey: Keys.code)
            restart()
        }
    }

    var isActive: Bool { transport != nil }

    @ObservationIgnored private let controller: TimerController
    @ObservationIgnored private var transport: MultipeerTransport?
    @ObservationIgnored private var isRunning = false
    /// Rebuilds the connection while nothing is connected, backing off 15 s → 2 min.
    @ObservationIgnored private var watchdog: Timer?
    @ObservationIgnored private var lastRestart = Date.distantPast
    @ObservationIgnored private var retryDelay = SyncService.minRetryDelay
    private static let minRetryDelay: TimeInterval = 15
    private static let maxRetryDelay: TimeInterval = 120

    private enum Keys {
        static let enabled = "sync.enabled"
        static let code = "sync.pairingCode"
    }

    /// How far back live updates include history; a full exchange happens on every connect.
    static let liveHistoryWindow: TimeInterval = 24 * 60 * 60

    init(controller: TimerController) {
        self.controller = controller
        let defaults = UserDefaults.standard
        // Experimental, so off until turned on.
        isEnabled = defaults.object(forKey: Keys.enabled) as? Bool ?? false
        pairingCode = defaults.string(forKey: Keys.code) ?? ""
    }

    /// Starts advertising and browsing (call when the app becomes active).
    func start() {
        isRunning = true
        restart()
        if watchdog == nil {
            let timer = Timer(timeInterval: 5, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.checkConnection() }
            }
            RunLoop.main.add(timer, forMode: .common)
            watchdog = timer
        }
    }

    /// Drops and rebuilds the connection now, e.g. after the Mac wakes or unlocks.
    func reconnect() {
        guard isRunning else { return }
        log.info("reconnecting")
        restart()
    }

    private func checkConnection() {
        guard isRunning, isEnabled, PairingCode.isUsable(pairingCode) else { return }
        if !connectedPeers.isEmpty {
            retryDelay = Self.minRetryDelay
            return
        }
        guard Date().timeIntervalSince(lastRestart) >= retryDelay else { return }
        log.info("no peers for \(Int(self.retryDelay)) s; rebuilding the connection")
        retryDelay = min(retryDelay * 2, Self.maxRetryDelay)
        restart()
    }

    /// Stops networking (call when the app goes to the background).
    func stop() {
        isRunning = false
        watchdog?.invalidate()
        watchdog = nil
        restart()
    }

    /// Sends what changed to connected peers.
    func broadcast(_ changes: AppState.Changes) {
        guard let transport, !connectedPeers.isEmpty, !changes.isEmpty else { return }
        let since = controller.now - Self.liveHistoryWindow
        send(controller.app.syncSnapshot(sessionsSince: since), via: transport, to: nil)
    }

    // MARK: Internals

    private func restart() {
        lastRestart = Date()
        transport?.stop()
        transport = nil
        connectedPeers = []
        guard isRunning, isEnabled, PairingCode.isUsable(pairingCode) else { return }

        let transport = MultipeerTransport(
            deviceID: controller.app.deviceID,
            displayName: Self.deviceName,
            code: pairingCode,
            callbacks: .init(
                peersChanged: { [weak self] peers in self?.connectedPeers = peers },
                peerConnected: { [weak self] peer in self?.sendFull(to: peer) },
                received: { [weak self] data in self?.receive(data) }
            )
        )
        self.transport = transport
        transport.start()
    }

    private func sendFull(to peer: String) {
        guard let transport else { return }
        log.info("connected to \(peer, privacy: .public); sending full snapshot")
        send(controller.app.syncSnapshot(), via: transport, to: peer)
    }

    private func send(_ snapshot: SyncSnapshot, via transport: MultipeerTransport, to peer: String?) {
        let message = SyncMessage(senderID: controller.app.deviceID, sentAt: controller.now, snapshot: snapshot)
        do {
            transport.send(try message.encoded(), to: peer)
        } catch {
            log.error("encode failed: \(error.localizedDescription)")
        }
    }

    private func receive(_ data: Data) {
        do {
            let message = try SyncMessage.decode(data)
            guard message.senderID != controller.app.deviceID else { return }
            controller.merge(message.snapshot)
        } catch SyncMessageError.unsupportedVersion(let version) {
            controller.lastError = "A nearby device runs a newer upomo (sync v\(version)). Update this one to sync."
        } catch {
            log.error("bad message: \(error.localizedDescription)")
        }
    }

    private static var deviceName: String {
        #if canImport(UIKit)
        UIDevice.current.name
        #else
        Host.current().localizedName ?? "Mac"
        #endif
    }
}
