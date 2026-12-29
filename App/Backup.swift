import Foundation
import CryptoKit
import Security

enum Backup {
    struct Envelope: Codable {
        let format: String
        let salt: Data
        let sealed: Data
    }
    static let header = "prepro-aes-gcm-v1"
    static func export(_ library: Library,passphrase: String?) async throws -> Data {
        let payload = try JSONEncoder().encode(library.durable)
        guard let passphrase else { return payload }
        guard passphrase.count >= 12 else { throw Issue("Use at least 12 characters for backup protection.") }
        var random = [UInt8](repeating:0,count:32)
        guard SecRandomCopyBytes(kSecRandomDefault,random.count,&random) == errSecSuccess else { throw Issue("Cannot create a backup salt.") }
        let salt = Data(random)
        let key = SymmetricKey(data:try await Credential.derive(passphrase,salt:salt))
        let box = try AES.GCM.seal(payload,using:key,authenticating:Data(header.utf8))
        guard let sealed = box.combined else { throw Issue("Cannot protect the backup.") }
        return try JSONEncoder().encode(Envelope(format:header,salt:salt,sealed:sealed))
    }
    static func inspect(_ bytes: Data,passphrase: String?) async throws -> Library {
        guard bytes.count <= 90*1024*1024 else { throw Issue("Backup too large.") }
        if let box = try? JSONDecoder().decode(Envelope.self,from:bytes) {
            guard box.format == header, box.salt.count == 32, let passphrase, !passphrase.isEmpty else {
                throw Issue("Use the original backup passphrase and a supported backup version.")
            }
            let key = SymmetricKey(data:try await Credential.derive(passphrase,salt:box.salt))
            let data: Data
            do { data = try AES.GCM.open(AES.GCM.SealedBox(combined:box.sealed),using:key,authenticating:Data(header.utf8)) }
            catch { throw Issue("Passphrase incorrect or backup damaged.") }
            return try Library.decode(data)
        }
        if passphrase != nil { throw Issue("Expected an encrypted backup. To inspect plain JSON, turn off backup encryption first.") }
        return try Library.decode(bytes)
    }
}
