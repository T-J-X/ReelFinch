import Foundation
#if os(Linux)
import COpenSSL
#else
import CryptoKit
#endif

/// A common SHA-256 checksum of encoded plans and journal frames. Media is never read here.
package func evidenceDigest(_ data: Data) -> [UInt8]? {
    #if os(Linux)
    var digest = [UInt8](repeating: 0, count: Int(SHA256_DIGEST_LENGTH))
    let success = data.withUnsafeBytes { bytes in
        SHA256(bytes.bindMemory(to: UInt8.self).baseAddress, bytes.count, &digest) != nil
    }
    return success ? digest : nil
    #else
    return Array(SHA256.hash(data: data))
    #endif
}
