import Foundation
@preconcurrency import MultipeerConnectivity // MCPeerID is immutable and safe to pass between queues
import OSLog
import UpomoCore

private let log = Logger(subsystem: "dev.andples.upomo", category: "multipeer")

/// Finds nearby upomo devices over Wi-Fi / Bluetooth (no internet needed) and exchanges data with
/// those that know the same pairing code.
///
/// Each instance has a fixed device ID and code; to change the code, make a new transport.
/// MultipeerConnectivity calls delegates on its own queues; callbacks are delivered on the main actor.
final class MultipeerTransport: NSObject, @unchecked Sendable {
    /// Bonjour service `_upomo-sync._tcp` / `_udp`, declared in both apps' Info.plist.
    static let serviceType = "upomo-sync"

    struct Callbacks: Sendable {
        var peersChanged: @MainActor @Sendable ([String]) -> Void
        var peerConnected: @MainActor @Sendable (String) -> Void
        var received: @MainActor @Sendable (Data) -> Void
    }

    private let deviceID: String
    private let code: String
    private let callbacks: Callbacks
    private let me: MCPeerID
    private let session: MCSession
    private let advertiser: MCNearbyServiceAdvertiser
    private let browser: MCNearbyServiceBrowser
    /// Peers we can currently see and invite (we invite only those with a larger device ID).
    private var invitable: [MCPeerID: String] = [:]
    private let lock = NSLock()
    private var stopped = false

    init(deviceID: String, displayName: String, code: String, callbacks: Callbacks) {
        self.deviceID = deviceID
        self.code = code
        self.callbacks = callbacks
        // MCPeerID display names are limited to 63 UTF-8 bytes.
        me = MCPeerID(displayName: String(displayName.utf8.prefix(60)) ?? "upomo")
        session = MCSession(peer: me, securityIdentity: nil, encryptionPreference: .required)
        advertiser = MCNearbyServiceAdvertiser(peer: me, discoveryInfo: ["id": deviceID], serviceType: Self.serviceType)
        browser = MCNearbyServiceBrowser(peer: me, serviceType: Self.serviceType)
        super.init()
        session.delegate = self
        advertiser.delegate = self
        browser.delegate = self
    }

    func start() {
        advertiser.startAdvertisingPeer()
        browser.startBrowsingForPeers()
    }

    func stop() {
        lock.withLock { stopped = true; invitable = [:] }
        advertiser.stopAdvertisingPeer()
        browser.stopBrowsingForPeers()
        session.disconnect()
    }

    /// Sends to every connected peer, or only to the peer named `peer`.
    func send(_ data: Data, to peer: String? = nil) {
        let peers = session.connectedPeers.filter { peer == nil || $0.displayName == peer }
        guard !peers.isEmpty else { return }
        do {
            try session.send(data, toPeers: peers, with: .reliable)
        } catch {
            log.error("send failed: \(error.localizedDescription)")
        }
    }

    private func reportPeers() {
        let names = session.connectedPeers.map(\.displayName).sorted()
        let callback = callbacks.peersChanged
        Task { @MainActor in callback(names) }
    }
}

extension MultipeerTransport: MCNearbyServiceBrowserDelegate {
    func browser(_ browser: MCNearbyServiceBrowser, foundPeer peerID: MCPeerID, withDiscoveryInfo info: [String: String]?) {
        // Only one side invites (the smaller device ID), so two devices don't cross-invite.
        guard let theirID = info?["id"], deviceID < theirID else { return }
        lock.withLock { invitable[peerID] = theirID }
        invite(peerID)
    }

    func browser(_ browser: MCNearbyServiceBrowser, lostPeer peerID: MCPeerID) {
        lock.withLock { _ = invitable.removeValue(forKey: peerID) }
    }

    private func invite(_ peerID: MCPeerID) {
        guard let theirID = lock.withLock({ stopped ? nil : invitable[peerID] }),
              !session.connectedPeers.contains(peerID) else { return }
        let invitation = PairingInvitation(code: code, inviter: deviceID, invitee: theirID)
        guard let context = try? JSONEncoder().encode(invitation) else { return }
        log.info("inviting \(peerID.displayName, privacy: .public)")
        browser.invitePeer(peerID, to: session, withContext: context, timeout: 15)
    }

    func browser(_ browser: MCNearbyServiceBrowser, didNotStartBrowsingForPeers error: Error) {
        log.error("browsing failed: \(error.localizedDescription)")
    }
}

extension MultipeerTransport: MCNearbyServiceAdvertiserDelegate {
    func advertiser(
        _ advertiser: MCNearbyServiceAdvertiser,
        didReceiveInvitationFromPeer peerID: MCPeerID,
        withContext context: Data?,
        invitationHandler: @escaping (Bool, MCSession?) -> Void
    ) {
        let invitation = context.flatMap { try? JSONDecoder().decode(PairingInvitation.self, from: $0) }
        let accepted = invitation?.isValid(code: code, invitee: deviceID) ?? false
        log.info("invitation from \(peerID.displayName, privacy: .public): \(accepted ? "accepted" : "rejected")")
        invitationHandler(accepted, accepted ? session : nil)
    }

    func advertiser(_ advertiser: MCNearbyServiceAdvertiser, didNotStartAdvertisingPeer error: Error) {
        log.error("advertising failed: \(error.localizedDescription)")
    }
}

extension MultipeerTransport: MCSessionDelegate {
    func session(_ session: MCSession, peer peerID: MCPeerID, didChange state: MCSessionState) {
        reportPeers()
        if state == .notConnected {
            // A failed or dropped connection doesn't produce another "found peer", so retry
            // ourselves while the peer is still visible (e.g. after the Mac wakes from sleep).
            log.info("\(peerID.displayName, privacy: .public) disconnected; retrying in 3 s")
            DispatchQueue.global().asyncAfter(deadline: .now() + 3) { [weak self] in self?.invite(peerID) }
        }
        if state == .connected {
            let name = peerID.displayName
            let callback = callbacks.peerConnected
            Task { @MainActor in callback(name) }
        }
    }

    func session(_ session: MCSession, didReceive data: Data, fromPeer peerID: MCPeerID) {
        let callback = callbacks.received
        Task { @MainActor in callback(data) }
    }

    func session(_ session: MCSession, didReceive stream: InputStream, withName streamName: String, fromPeer peerID: MCPeerID) {}
    func session(_ session: MCSession, didStartReceivingResourceWithName resourceName: String, fromPeer peerID: MCPeerID, with progress: Progress) {}
    func session(_ session: MCSession, didFinishReceivingResourceWithName resourceName: String, fromPeer peerID: MCPeerID, at localURL: URL?, withError error: Error?) {}
}
