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
    private var authorization: Authorization?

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
    public func open() async {
        guard !isConnecting else { return }
        state = .connecting
        do {
            switch method {
            case .key(let key):
                try await openCopy(with: try Server(url: address, key: key))
            case .browser(let client, let keychain, let service):
                let authorization = try Authorization(
                    server: address, client: client, keychain: keychain, service: service)
                self.authorization = authorization
                guard let credential = try authorization.credential() else {
                    state = .needsSignIn
                    return
                }
                try await openCopy(with: try Server(url: address, credential: credential))
            }
        } catch {
            state = .failed(error.localizedDescription)
        }
    }

    /// Signs in through the browser, then opens the copy.
    ///
    /// A key connection has nothing to sign in to.
    public func signIn(using session: WebAuthenticationSession) async {
        guard !isConnecting, let authorization else { return }
        state = .connecting
        do {
            let credential = try await authorization.signIn(using: session)
            try await openCopy(with: try Server(url: address, credential: credential))
        } catch SignInError.canceled {
            state = .needsSignIn
        } catch {
            state = .failed(error.localizedDescription)
        }
    }

    /// Closes the copy and ends the sign-in, so the person has to sign in again.
    public func signOut() async {
        await closeCopy()
        do {
            _ = try await authorization?.signOut()
            state = authorization == nil ? .idle : .needsSignIn
        } catch {
            state = .failed(error.localizedDescription)
        }
    }

    /// Closes the copy and leaves the sign-in as it is.
    public func close() async {
        await closeCopy()
        state = .idle
    }

    private var isConnecting: Bool {
        if case .connecting = state { true } else { false }
    }

    private func closeCopy() async {
        if case .open(_, let copy) = state { await copy.close() }
    }

    private func openCopy(with server: Server) async throws {
        let description = try await services.describe(server)
        let store = try stores.store(forInstance: description.instanceId)
        let copy = try await services.openCopy(store, server)
        state = .open(Instance(id: description.instanceId, name: description.name, address: address), copy)
    }
}
