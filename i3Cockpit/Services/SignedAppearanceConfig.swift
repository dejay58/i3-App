import Foundation
import CryptoKit

enum SignedAppearanceConfig {
    static let publicKeyBase64 = "yyL7G0LddoutE6TTEFpV8E2sfzeh2MAbq7C6Ae34ZzU="
    struct Envelope: Decodable { let payload: String; let signature: String }
    static func verifiedRelease(from data: Data) throws -> AppearanceRelease {
        guard data.count <= 32768 else { throw Failure.invalid }
        let envelope = try JSONDecoder().decode(Envelope.self, from: data)
        guard let payload = Data(base64Encoded: envelope.payload), payload.count <= 16384,
              let signature = Data(base64Encoded: envelope.signature),
              let keyData = Data(base64Encoded: publicKeyBase64) else { throw Failure.invalid }
        let key = try Curve25519.Signing.PublicKey(rawRepresentation: keyData)
        guard key.isValidSignature(signature, for: payload) else { throw Failure.invalid }
        let release = try JSONDecoder().decode(AppearanceRelease.self, from: payload)
        guard release.isValid else { throw Failure.invalid }
        return release
    }
    enum Failure: Error { case invalid }
}
