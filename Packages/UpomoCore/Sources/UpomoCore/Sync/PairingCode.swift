#if canImport(CryptoKit)
import CryptoKit
import Foundation

/// A short code typed on both devices so only your own devices sync with each other.
///
/// The code is never sent: an invitation carries an HMAC of both device IDs keyed by the code,
/// which the receiver recomputes. Device-local, so it is not part of exported settings.
public enum PairingCode {
    /// Unambiguous characters (no 0/O, 1/I).
    static let alphabet = Array("ABCDEFGHJKLMNPQRSTUVWXYZ23456789")
    public static let length = 6

    public static func generate() -> String {
        var generator = SystemRandomNumberGenerator()
        return String((0..<length).map { _ in alphabet.randomElement(using: &generator)! })
    }

    /// Uppercased letters and digits only, so "ab3-k9z " matches "AB3K9Z".
    public static func normalize(_ code: String) -> String {
        String(code.uppercased().filter { $0.isASCII && ($0.isLetter || $0.isNumber) })
    }

    public static func isUsable(_ code: String) -> Bool {
        normalize(code).count >= 4
    }

    /// Proof that the inviter knows `code`, bound to both device IDs so it can't be replayed elsewhere.
    public static func token(code: String, inviter: String, invitee: String) -> Data {
        let key = SymmetricKey(data: Data(normalize(code).utf8))
        let message = Data("upomo-pair|\(inviter)|\(invitee)".utf8)
        return Data(HMAC<SHA256>.authenticationCode(for: message, using: key))
    }

    public static func verify(_ token: Data, code: String, inviter: String, invitee: String) -> Bool {
        let key = SymmetricKey(data: Data(normalize(code).utf8))
        let message = Data("upomo-pair|\(inviter)|\(invitee)".utf8)
        return HMAC<SHA256>.isValidAuthenticationCode(token, authenticating: message, using: key)
    }
}

/// The invitation context a device sends when inviting a peer.
public struct PairingInvitation: Codable, Equatable, Sendable {
    public var deviceID: String
    public var token: Data

    public init(code: String, inviter: String, invitee: String) {
        self.deviceID = inviter
        self.token = PairingCode.token(code: code, inviter: inviter, invitee: invitee)
    }

    /// Whether this invitation was made with `code` for the device `invitee`.
    public func isValid(code: String, invitee: String) -> Bool {
        PairingCode.isUsable(code) && PairingCode.verify(token, code: code, inviter: deviceID, invitee: invitee)
    }
}
#endif
