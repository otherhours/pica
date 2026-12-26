import CryptoKit
import Foundation
import Security

/// Authenticated field-level encryption (`AES-256-GCM`) and keyed blind indexing (`HMAC-SHA256`)
/// using domain-separated subkeys derived from a single 256-bit master key via `HKDF-SHA256`.
public struct LedgerCipher: Sendable {
  public static let ciphertextPrefix = "enc:v1:"

  private let encryptionKey: SymmetricKey
  private let blindIndexKey: SymmetricKey

  public init(masterKey: SymmetricKey) {
    let salt = Data("com.otherhours.pica.ledger.v1".utf8)
    self.encryptionKey = HKDF<SHA256>.deriveKey(
      inputKeyMaterial: masterKey,
      salt: salt,
      info: Data("pica.ledger.aes-gcm.v1".utf8),
      outputByteCount: 32
    )
    self.blindIndexKey = HKDF<SHA256>.deriveKey(
      inputKeyMaterial: masterKey,
      salt: salt,
      info: Data("pica.ledger.blind-index.v1".utf8),
      outputByteCount: 32
    )
  }

  public static func randomMasterKey() -> SymmetricKey {
    SymmetricKey(size: .bits256)
  }

  // MARK: - Authenticated Encryption

  public func encrypt(_ plaintext: String) throws -> String {
    let sealed = try AES.GCM.seal(Data(plaintext.utf8), using: encryptionKey)
    guard let combined = sealed.combined else {
      throw StorageError.encryptionFailed
    }
    return Self.ciphertextPrefix + combined.base64EncodedString()
  }

  public func encryptOptional(_ plaintext: String?) throws -> String? {
    guard let plaintext else { return nil }
    return try encrypt(plaintext)
  }

  public func encryptInt64(_ value: Int64) throws -> String {
    try encrypt(String(value))
  }

  public func encryptOptionalInt64(_ value: Int64?) throws -> String? {
    guard let value else { return nil }
    return try encryptInt64(value)
  }

  public func encryptInt(_ value: Int) throws -> String {
    try encryptInt64(Int64(value))
  }

  public func encryptOptionalInt(_ value: Int?) throws -> String? {
    guard let value else { return nil }
    return try encryptInt(value)
  }

  public func decrypt(_ ciphertext: String) throws -> String {
    guard ciphertext.hasPrefix(Self.ciphertextPrefix) else {
      throw StorageError.decryptionFailed
    }
    let encoded = ciphertext.dropFirst(Self.ciphertextPrefix.count)
    guard let combined = Data(base64Encoded: String(encoded)) else {
      throw StorageError.decryptionFailed
    }
    do {
      let box = try AES.GCM.SealedBox(combined: combined)
      let opened = try AES.GCM.open(box, using: encryptionKey)
      guard let string = String(data: opened, encoding: .utf8) else {
        throw StorageError.decryptionFailed
      }
      return string
    } catch {
      throw StorageError.decryptionFailed
    }
  }

  public func decryptOptional(_ ciphertext: String?) throws -> String? {
    guard let ciphertext else { return nil }
    return try decrypt(ciphertext)
  }

  public func decryptInt64(_ ciphertext: String) throws -> Int64 {
    let text = try decrypt(ciphertext)
    guard let value = Int64(text) else {
      throw StorageError.decryptionFailed
    }
    return value
  }

  public func decryptOptionalInt64(_ ciphertext: String?) throws -> Int64? {
    guard let ciphertext else { return nil }
    return try decryptInt64(ciphertext)
  }

  public func decryptInt(_ ciphertext: String) throws -> Int {
    let value = try decryptInt64(ciphertext)
    guard let intValue = Int(exactly: value) else {
      throw StorageError.decryptionFailed
    }
    return intValue
  }

  public func decryptOptionalInt(_ ciphertext: String?) throws -> Int? {
    guard let ciphertext else { return nil }
    return try decryptInt(ciphertext)
  }

  // MARK: - Blind Indexing

  /// Deterministic keyed `HMAC-SHA256` token for SQL `PRIMARY KEY` / `UNIQUE` / equality lookups
  /// without exposing plaintext values or unsalted hashes on disk.
  public func blindIndex(domain: String, value: String) -> String {
    let payload = Data("\(domain):\(value)".utf8)
    let mac = HMAC<SHA256>.authenticationCode(for: payload, using: blindIndexKey)
    return mac.map { String(format: "%02x", $0) }.joined()
  }
}

/// Manages the local-only 256-bit ledger master key in the macOS Keychain.
/// Deliberately non-synchronizable (`kSecAttrSynchronizable = false`) so the key never leaves the Mac.
public enum KeychainKeyStore {
  public static let defaultService = "com.otherhours.pica.ledger"
  public static let defaultAccount = "ledger-master-key-v1"

  public static func loadOrCreateKey(
    service: String = defaultService,
    account: String = defaultAccount
  ) throws -> SymmetricKey {
    if let existing = try loadKey(service: service, account: account) {
      return existing
    }
    let key = LedgerCipher.randomMasterKey()
    let data = key.withUnsafeBytes { Data($0) }
    let addQuery: [CFString: Any] = [
      kSecClass: kSecClassGenericPassword,
      kSecAttrService: service,
      kSecAttrAccount: account,
      kSecAttrLabel: "Pica Ledger Encryption Key",
      kSecAttrSynchronizable: kCFBooleanFalse!,
      kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
      kSecValueData: data,
    ]
    let status = SecItemAdd(addQuery as CFDictionary, nil)
    if status == errSecSuccess {
      return key
    }
    if status == errSecDuplicateItem, let existing = try loadKey(service: service, account: account) {
      return existing
    }
    throw StorageError.keychainError(status)
  }

  public static func loadKey(
    service: String = defaultService,
    account: String = defaultAccount
  ) throws -> SymmetricKey? {
    let query: [CFString: Any] = [
      kSecClass: kSecClassGenericPassword,
      kSecAttrService: service,
      kSecAttrAccount: account,
      kSecAttrSynchronizable: kCFBooleanFalse!,
      kSecReturnData: kCFBooleanTrue!,
      kSecMatchLimit: kSecMatchLimitOne,
    ]
    var item: CFTypeRef?
    let status = SecItemCopyMatching(query as CFDictionary, &item)
    if status == errSecItemNotFound {
      return nil
    }
    guard status == errSecSuccess else {
      throw StorageError.keychainError(status)
    }
    guard let data = item as? Data, data.count == 32 else {
      throw StorageError.decryptionFailed
    }
    return SymmetricKey(data: data)
  }

  public static func deleteKey(
    service: String = defaultService,
    account: String = defaultAccount
  ) throws {
    let query: [CFString: Any] = [
      kSecClass: kSecClassGenericPassword,
      kSecAttrService: service,
      kSecAttrAccount: account,
      kSecAttrSynchronizable: kCFBooleanFalse!,
    ]
    let status = SecItemDelete(query as CFDictionary)
    guard status == errSecSuccess || status == errSecItemNotFound else {
      throw StorageError.keychainError(status)
    }
  }
}
