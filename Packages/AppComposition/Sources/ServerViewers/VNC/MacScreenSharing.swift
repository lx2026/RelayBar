import Foundation
#if os(macOS)
import BigInt
import CommonCrypto
import CryptoKit
import Security
#endif

/// Apple Remote Desktop authentication (RFB security type 30) inside the existing SSH connection.
/// The legacy wire format fixes the key derivation, cipher and two null-terminated 64-byte fields.
enum MacScreenSharing {
    #if os(macOS)
    // SHA-256 of the big-endian RFC 2409 group 2 and RFC 3526 groups 5, 14, 15 and 16.
    // Recognizing these avoids an expensive primality test on every connection, especially
    // for Macs that offer a 4096-bit modulus with generator 5.
    private static let modpGroups: Set<String> = [
        "3f35a3f5f6c4376a744acad409bb22f8d897f949d2311d885adaa890981b67a0",
        "64fcc83ec403930bf18393dbc883ccaa1fbb08ac876f77f7aa99748ca945019b",
        "d66436f79bbd6b2e38c0ffbd079be904d2641415e2e67140e09448be9a60890e",
        "48cf8b092fbce4359d9871abf74f98e25b6163379eaa15cd9087e800c6d1c55c",
        "4ee95187682bcb230ad26a95205f6920e84708f6251b3894329b09ec23919e33"
    ]

    #endif

    static func validate(username: String, password: String) throws {
        for value in [username, password] {
            guard !value.isEmpty, value.utf8.count < 64, !value.utf8.contains(0) else {
                throw VNCError.macCredentials
            }
        }
    }

    #if os(macOS)
    static func reply(_ input: VNCInput, username: String, password: String) async throws -> Data {
        try validate(username: username, password: password)
        let generator = try await input.number(2)
        let width = try await input.number(2)
        guard (128...512).contains(width), generator > 1 else { throw VNCError.invalid }
        let prime = Data(try await input.take(width))
        let modulus = BigUInt(prime)
        let peer = BigUInt(Data(try await input.take(width)))
        try Task.checkCancellation()
        let fingerprint = SHA256.hash(data: prime).map { String(format: "%02x", $0) }.joined()
        guard modulus.bitWidth == width * 8, modulus % 2 == 1,
              peer > 1, peer < modulus - 1,
              modpGroups.contains(fingerprint) || (width <= 256 && modulus.isPrime(rounds: 8))
        else { throw VNCError.invalid }
        try Task.checkCancellation()
        // Generate fresh ephemeral material and unpredictable padding for every attempt.
        var random = Data(count: 160)
        defer { random.resetBytes(in: 0..<160) }
        let generated = random.withUnsafeMutableBytes {
            SecRandomCopyBytes(kSecRandomDefault, $0.count, $0.baseAddress!)
        }
        guard generated == errSecSuccess else { throw VNCError.invalid }
        random[0] |= 0x80
        let exponent = BigUInt(Data(random.prefix(32)))
        func fixedWidth(_ number: BigUInt) throws -> Data {
            guard number > 1, number < modulus - 1 else { throw VNCError.invalid }
            let encoded = number.serialize()
            return Data(count: width - encoded.count) + encoded
        }
        let publicKey = try fixedWidth(BigUInt(generator).power(exponent, modulus: modulus))
        let shared = try fixedWidth(peer.power(exponent, modulus: modulus))
        let key = Array(Insecure.MD5.hash(data: shared))
        try Task.checkCancellation()
        for (offset, text) in [(32, username), (96, password)] {
            random.replaceSubrange(offset..<(offset + text.utf8.count), with: text.utf8)
            random[offset + text.utf8.count] = 0
        }
        var encrypted = [UInt8](repeating: 0, count: 128)
        var written = 0
        let status = random.withUnsafeBytes { bytes in
            CCCrypt(CCOperation(kCCEncrypt), CCAlgorithm(kCCAlgorithmAES), CCOptions(kCCOptionECBMode),
                    key, key.count, nil, bytes.baseAddress!.advanced(by: 32), 128, &encrypted, 128, &written)
        }
        guard status == kCCSuccess, written == 128 else { throw VNCError.invalid }
        return Data(encrypted) + publicKey
    }
    #endif
}
