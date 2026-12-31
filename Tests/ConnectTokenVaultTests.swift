import Foundation
import Security
import Testing
@testable import SederNotebook

struct ConnectTokenVaultTests {
    let origin = URL(string: "https://\(UUID().uuidString.lowercased()).example")!

    @Test func theTokenStaysOnThisIPadAndOpensAfterTheFirstUnlock() {
        let item = TokenVault.newItem(Data("x".utf8), origin: origin)
        #expect(item[kSecAttrAccessible as String] as? String == kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly as String)
        #expect(item[kSecAttrSynchronizable as String] as? Bool == false)
        #expect(item[kSecUseDataProtectionKeychain as String] as? Bool == true)
        #expect(item[kSecAttrAccount as String] as? String == origin.absoluteString)
        // Found again by the same names, and one address never by another's.
        #expect(TokenVault.item(origin: origin)[kSecAttrAccount as String] as? String == origin.absoluteString)
    }

    /// Kept, read, replaced and gone. A test run that is not signed has no Keychain of its own and
    /// is told so (-34018); there the attributes above are all that can be checked.
    @Test func keptReadReplacedAndGone() throws {
        let vault = TokenVault.keychain(origin: origin)
        do { try vault.clear() } catch let failure as TokenVault.Failure where failure.status == errSecMissingEntitlement { return }
        defer { try? vault.clear() }
        #expect(try vault.read() == nil)
        for value in ["spn_one", "spn_two"] {
            let token = PenToken(token: Secret(value), account: "a")
            try vault.save(token)
            #expect(try vault.read() == token)
        }
        #expect(try TokenVault.keychain(origin: URL(string: "https://other.example")!).read() == nil)
        try vault.clear()
        #expect(try vault.read() == nil)
    }
}

extension TokenVault {
    /// A vault in memory, and what is in it.
    nonisolated static func memory(_ token: PenToken? = nil) -> (vault: TokenVault, held: Locked<PenToken?>) {
        let held = Locked(token)
        return (TokenVault(read: { held.withLock { $0 } },
                           save: { new in held.withLock { $0 = new } },
                           clear: { held.withLock { $0 = nil } }), held)
    }
}
