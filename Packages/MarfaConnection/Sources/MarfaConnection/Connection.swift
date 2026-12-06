import AuthenticationServices
import Foundation
import Marfa
import Observation
import SwiftUI

/// One Marfa: the sign-in to it and the working copy of it.
///
/// An app makes a connection for each Marfa it shows and passes it down to what needs it. A connection holds no global
/// state and shares nothing with another, so an app can show one Marfa now and several later.
@MainActor
@Observable
public final class Connection {
    /// What the app is told about the Marfa it opened.
    public struct Instance: Sendable, Hashable {
        /// The instance ID, which names the working copy's folder.
        public let id: String
        public let name: String
        public let address: URL
    }

    /// Where a connection stands.
    public enum State: Sendable {
        /// Nothing has been tried.
        case idle
        /// The Marfa wants the person to sign in.
        case needsSignIn
        /// Signing in, or opening the copy.
        case connecting
        /// The copy is open.
        case open(Instance, WorkingCopy)
        /// The attempt failed; the text says why, for the person to read.
        case failed(String)
    }

    /// The two calls that reach a Marfa and the disk, which a test replaces.
    public struct Services: Sendable {
        public var describe: @Sendable (Server) async throws -> InstanceDescription
        public var openCopy: @Sendable (_ store: URL, _ server: Server) async throws -> WorkingCopy

        public init(
            describe: @escaping @Sendable (Server) async throws -> InstanceDescription,
            openCopy: @escaping @Sendable (URL, Server) async throws -> WorkingCopy
        ) {
            self.describe = describe
            self.openCopy = openCopy
        }

        public static let live = Services(
            describe: { try await $0.instanceDescription() },
            openCopy: { store, server in try await WorkingCopy.open(store: store, server: server) })
    }

    public let address: URL
    public private(set) var state: State = .idle

    private let method: SignInMethod
    private let stores: StoreLocation
    private let services: Services
    private var kept: Authorization?
    private var verifying: Task<Void, Never>?

    public init(address: URL, method: SignInMethod, stores: StoreLocation, services: Services = .live) {
        self.address = address
        self.method = method
        self.stores = stores
        self.services = services
    }

    /// A connection to the Marfa that `MARFA_API_URL` and `MARFA_API_KEY` name, or `nil` when neither is set.
    ///
    /// It signs in with the key and so reaches no keychain. One variable without the other throws.
    public static func fromEnvironment(
        _ environment: [String: String] = ProcessInfo.processInfo.environment, stores: StoreLocation,
        services: Services = .live
    ) throws(Server.EnvironmentError) -> Connection? {
        guard let server = try Server.fromEnvironment(environment) else { return nil }
        return Connection(address: server.url, method: .key(server.key), stores: stores, services: services)
    }

    /// Opens the copy with the sign-in already kept, or says the person has to sign in.
    ///
    /// For a Marfa the app has opened before, the copy opens at once and the Marfa is asked who it is afterwards, so the
    /// app works offline. The first time, it waits for the Marfa.
    public func open() async {
        guard !isConnecting else { return }
        if case .open = state { return }
        state = .connecting
        do {
            switch method {
            case .key(let key):
                try await openCopy(with: try Server(url: address, key: key))
            case .browser:
                guard let credential = try authorization()?.credential() else {
                    state = .needsSignIn
                    return
                }
                try await openCopy(with: try Server(url: address, credential: credential))
            }
        } catch {
            fail(error)
        }
    }

    /// Signs in through the browser, then opens the copy.
    ///
    /// A key connection has nothing to sign in to.
    public func signIn(using session: WebAuthenticationSession) async {
        await signIn { authorization in try await authorization.signIn(using: session) }
    }

    func signIn(performing signIn: (Authorization) async throws -> Credential) async {
        guard !isConnecting, let authorization = try? authorization() else { return }
        state = .connecting
        do {
            let credential = try await signIn(authorization)
            try await openCopy(with: try Server(url: address, credential: credential))
        } catch SignInError.canceled {
            state = .needsSignIn
        } catch {
            fail(error)
        }
    }

    /// Closes the copy and ends the sign-in, so the person has to sign in again.
    public func signOut() async {
        await closeCopy()
        state = .connecting
        do {
            _ = try await authorization()?.signOut()
            state = kept == nil ? .idle : .needsSignIn
        } catch {
            fail(error)
        }
    }

    /// Closes the copy and leaves the sign-in as it is.
    public func close() async {
        await closeCopy()
        state = .idle
    }

    /// Waits for the check of the Marfa's identity that follows an open from what the app remembers.
    func settled() async {
        await verifying?.value
    }

    private var isConnecting: Bool {
        if case .connecting = state { true } else { false }
    }

    /// The sign-in for a browser connection, made once; `nil` for a key.
    private func authorization() throws(SignInError) -> Authorization? {
        if let kept { return kept }
        guard case .browser(let client, let keychain, let service) = method else { return nil }
        let made = try Authorization(server: address, client: client, keychain: keychain, service: service)
        kept = made
        return made
    }

    private func fail(_ error: any Error) {
        if let error = error as? SignInError, error == .notSignedIn {
            state = .needsSignIn
        } else {
            state = .failed(Self.reason(for: error))
        }
    }

    /// The words to show the person for `error`: the package's own for its errors, which a bare `localizedDescription`
    /// would hide behind a generic phrase.
    public static func reason(for error: any Error) -> String {
        if let error = error as? any LocalizedError, let text = error.errorDescription { return text }
        switch error {
        case let error as SignInError: return error.description
        case let error as Server.EnvironmentError: return error.description
        case let error as Server.AddressError: return error.description
        case let error as StoreLocation.Failure: return error.description
        default: break
        }
        return error.localizedDescription
    }

    private func closeCopy() async {
        verifying?.cancel()
        verifying = nil
        if case .open(_, let copy) = state { await copy.close() }
    }

    private func openCopy(with server: Server) async throws {
        if let remembered = stores.knownInstance(at: address) {
            let copy = try await services.openCopy(try stores.store(forInstance: remembered.id), server)
            state = .open(Instance(id: remembered.id, name: remembered.name, address: address), copy)
            verify(copy, with: server, against: remembered)
            return
        }
        let description: InstanceDescription
        do {
            description = try await services.describe(server)
        } catch {
            let host = address.host() ?? address.absoluteString
            throw FirstOpenFailure(host: host, reason: Self.reason(for: error))
        }
        let store = try stores.store(forInstance: description.instanceId)
        let copy = try await services.openCopy(store, server)
        try? stores.remember(.init(id: description.instanceId, name: description.name), at: address)
        state = .open(Instance(id: description.instanceId, name: description.name, address: address), copy)
    }

    /// Asks the Marfa who it is, and closes the copy if it is not the one the app remembers at this address.
    private func verify(_ copy: WorkingCopy, with server: Server, against remembered: StoreLocation.KnownInstance) {
        let describe = services.describe
        verifying = Task { [weak self] in
            guard let description = try? await describe(server), !Task.isCancelled else { return }
            await self?.finishVerifying(copy, remembered: remembered, description: description)
        }
    }

    private func finishVerifying(
        _ copy: WorkingCopy, remembered: StoreLocation.KnownInstance, description: InstanceDescription
    ) async {
        guard case .open(let instance, let current) = state, current === copy else { return }
        if description.instanceId != remembered.id {
            try? stores.forget(address: address)
            let host = address.host() ?? address.absoluteString
            state = .failed(
                "\(host) is now a different Marfa from the one the app opened before, so its copy was closed. "
                    + "Try again to open the Marfa that is there now.")
            await copy.close()
        } else if description.name != remembered.name {
            try? stores.remember(.init(id: remembered.id, name: description.name), at: address)
            state = .open(Instance(id: instance.id, name: description.name, address: address), copy)
        }
    }
}

/// The first open of a Marfa needs the Marfa to answer, and it did not.
private struct FirstOpenFailure: LocalizedError {
    let host: String
    let reason: String

    var errorDescription: String? {
        "The app has not opened \(host) before, so it needs to reach it first. \(reason)"
    }
}
