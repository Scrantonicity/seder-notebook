import Foundation
import Observation

/// An account of the notebook alone: someone who signed in and has no account of the learning
/// platform. It brings no courses and keeps no page, and everything here works the same without it.
/// Nothing that happens to it touches a notebook: this file knows of none.
///
///     <library>/connection/notebook.json     who is signed in
///
/// The key is in the Keychain, in a place of its own, and goes only to the calls of `NotebookAPI`.
@Observable
final class NotebookAccount {
    enum State: Equatable {
        case none
        case signedIn
        /// The key ended: after a long time, or because the account moved into the platform's.
        case needsSignIn
    }

    private(set) var state = State.none
    /// As the platform last said. Nil until it did.
    var me: NotebookMe? { record?.me }
    /// Signing in again brings the courses.
    var isSederReady: Bool { me?.seder == .ready }

    /// What is in the Keychain, as one item: signing out is one change, and never half of it.
    nonisolated struct Keys: Codable, Equatable, Sendable {
        /// The key in use. `account` is the name this iPad gave it, in `Record` too.
        var current: PenToken?
        /// Keys nobody uses any more, which the platform is yet to be told of.
        var ending: [Secret] = []
    }

    struct Record: Codable, Equatable {
        var version = 1
        /// Made here, as the platform gives no name for the account. It ties the file to the key.
        var id = SederConnection.random()
        var me: NotebookMe?
    }

    private var record: Record?
    @ObservationIgnored private var key: PenToken?
    @ObservationIgnored private let address: URL
    @ObservationIgnored private let file: URL
    @ObservationIgnored private let vault: Vault<Keys>
    @ObservationIgnored private let session: URLSession
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private var asked = Date.distantPast
    /// The platform asked not to be asked before this.
    @ObservationIgnored private var quietUntil = Date.distantPast

    /// `folder` is the connection's own.
    init(address: URL, folder: URL, vault: Vault<Keys>? = nil, session: URLSession, now: @escaping () -> Date) {
        (self.address, self.session, self.now) = (address, session, now)
        file = folder.appending(path: "notebook.json")
        self.vault = vault ?? .keychain(origin: address, service: "seder-notebook.account")
        record = ConnectFile.read(Record.self, at: file)
        readKey()
    }

    private func readKey() {
        let keys = try? keys()
        guard record != nil else { return }
        // A Keychain that does not answer says nothing of the key: it is asked again at the front.
        key = keys?.current
        state = key == nil ? .needsSignIn : .signedIn
    }

    /// What the Keychain has. A key that is not of whoever is signed in here was left by an earlier
    /// install, or by signing out while the Keychain did not answer: it is not used, and waits to be ended.
    private func keys() throws -> Keys {
        var keys = try vault.read() ?? Keys()
        if let stray = keys.current, stray.account != record?.id {
            keys.current = nil
            keys.ending.append(stray.token)
            try vault.save(keys)
        }
        return keys
    }

    private func api(_ key: Secret) -> NotebookAPI { NotebookAPI(origin: address, token: key, session: session) }

    // MARK: Signing in

    /// Someone signed in, in place of whoever was here. Where it cannot be kept, nothing changed.
    func take(_ token: Secret) async throws {
        let (new, before) = (Record(), try? keys())
        do {
            var keys = try keys()
            if let old = keys.current { keys.ending.append(old.token) }
            keys.current = PenToken(token: token, account: new.id)
            try vault.save(keys)
            try ConnectFile.write(new, to: file)
        } catch {
            if var before {
                before.ending.append(token)
                try? vault.save(before)
            }
            if (try? await api(token).endKey()) != nil { forget(token) }
            throw error
        }
        (record, key, state) = (new, PenToken(token: token, account: new.id), .signedIn)
        (asked, quietUntil) = (.distantPast, .distantPast)
        await endOld()
    }

    // MARK: Asking

    /// At the opening and when the app comes to the front: who this is, ten minutes at least after
    /// the last time. Keys that could not be ended without a network are ended first.
    func refresh(anyway: Bool = false) async {
        await endOld()
        if key == nil, state == .needsSignIn { readKey() }
        guard let key, !isQuiet, anyway || !(0..<600).contains(now().timeIntervalSince(asked)) else { return }
        do {
            let me = try await api(key.token).me()
            guard self.key == key, var record else { return } // someone signed out, or in, meanwhile
            asked = now()
            record.me = me
            if record != self.record {
                self.record = record
                try? ConnectFile.write(record, to: file)
            }
        } catch {
            guard self.key == key else { return }
            learn(from: error, of: key)
        }
    }

    private var isQuiet: Bool { (0...3600).contains(quietUntil.timeIntervalSince(now())) }

    /// What a refusal means for the account. Everything but an ended key leaves it as it is: no
    /// network, a network's own page, and a platform that has these accounts closed for now.
    private func learn(from error: any Error, of key: PenToken) {
        switch error as? PenError {
        case .signedOut:
            self.key = nil
            state = .needsSignIn
            forget(key.token)
        case .tooOften(let wait): quietUntil = now() + min(wait, 3600)
        case .closedByInstitution: asked = now()
        default: break
        }
    }

    // MARK: Signing out, and deleting the account

    /// Signs out here at once, and ends the key there when there is a network.
    func signOut() async {
        drop()
        await endOld()
    }

    /// Nobody is signed in here any more. The key waits to be ended.
    func drop() {
        guard record != nil else { return }
        (record, key, state) = (nil, nil, .none)
        // The file goes too, also when the Keychain does not answer: the key is nobody's then.
        try? FileManager.default.removeItem(at: file)
        _ = try? keys()
    }

    /// Deletes the account on the platform, and then signs out here. Throws when it was not deleted,
    /// or when no answer said that it was, and then nothing changed here; `.signedOut` when the key
    /// had ended, and the account needs a sign-in first.
    func delete() async throws {
        guard let key else { throw PenError.signedOut }
        do { try await api(key.token).deleteAccount() } catch {
            if self.key == key { learn(from: error, of: key) }
            throw error
        }
        if self.key == key { drop() }
        forget(key.token)
    }

    private func endOld() async {
        for old in (try? keys())?.ending ?? [] where !isQuiet {
            do { try await api(old).endKey() } catch PenError.signedOut { // it ended by itself
            } catch PenError.tooOften(let wait) { return quietUntil = now() + min(wait, 3600)
            } catch { return } // no network: at the next time
            forget(old)
        }
    }

    /// The platform has no such key any more. Read anew: what is there may have changed meanwhile.
    private func forget(_ old: Secret) {
        guard var keys = try? vault.read() else { return }
        if keys.current?.token == old { keys.current = nil }
        keys.ending.removeAll { $0 == old }
        if keys == Keys() { try? vault.clear() } else { try? vault.save(keys) }
    }
}
