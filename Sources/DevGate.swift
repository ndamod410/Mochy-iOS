import Foundation
import CommonCrypto

/// Mochy Custom đã bỏ mật khẩu và mã hoá gói Dev. Phần còn lại là các hàm băm mà `PremiumGate` dùng chung:
/// không đổi `rounds` hay thuật toán, nếu không key Premium đã cấp sẽ không còn khớp.
enum DevGate {
    private static let rounds: UInt32 = 200_000

    static func pbkdf2(_ password: Data, salt: Data, length: Int) -> Data? {
        var out = [UInt8](repeating: 0, count: length)
        let status = password.withUnsafeBytes { (pw: UnsafeRawBufferPointer) -> Int32 in
            salt.withUnsafeBytes { (sl: UnsafeRawBufferPointer) -> Int32 in
                CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2),
                                     pw.bindMemory(to: Int8.self).baseAddress, password.count,
                                     sl.bindMemory(to: UInt8.self).baseAddress, salt.count,
                                     CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), rounds,
                                     &out, length)
            }
        }
        return status == Int32(kCCSuccess) ? Data(out) : nil
    }

    static func hex(_ d: Data) -> String { d.map { String(format: "%02x", $0) }.joined() }
}
