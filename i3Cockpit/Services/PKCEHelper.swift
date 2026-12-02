import Foundation
import CryptoKit
import Security

struct PKCEPair {
    let verifier: String
    let challenge: String
}

enum PKCEHelper {
    static func generate() -> PKCEPair {
        var bytes = [UInt8](repeating: 0, count: 32)
        let status = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        let rawData: Data
        if status == errSecSuccess {
            rawData = Data(bytes)
        } else {
            rawData = Data((UUID().uuidString + UUID().uuidString).utf8)
        }

        let verifier = base64URLEncode(rawData)
        let digest = SHA256.hash(data: Data(verifier.utf8))
        let challenge = base64URLEncode(Data(digest))
        return PKCEPair(verifier: verifier, challenge: challenge)
    }

    private static func base64URLEncode(_ data: Data) -> String {
        return data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}
