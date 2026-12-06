import Foundation
import Marfa
import MarfaConnection
import Observation
import Updates

/// What the app is made of: the connection to a Marfa and the updater.
///
/// This is the one place that decides how the app signs in and whether it updates itself. Everything below it gets a
/// `Connection` and never looks at the build.
@MainActor @Observable
final class AppRoot {
    /// The connection to the Marfa the app shows, once there is one.
    private(set) var connection: Connection?
    /// The updater, or nil where the build carries no feed or key. A Debug build has none.
    let updater: AppUpdater?
    /// Why the app could not make its connection, for the person to read.
    private(set) var problem: String?

    private let defaults: UserDefaults
    private let bundleIdentifier: String
    private let keychainAccessGroup: String?

    static let lastAddressKey = "lastAddress"

    init(
        environment: [String: String] = ProcessInfo.processInfo.environment, bundle: Bundle = .main,
        defaults: UserDefaults = .standard
    ) {
        self.defaults = defaults
        bundleIdentifier = bundle.bundleIdentifier ?? "app"
        keychainAccessGroup = bundle.object(forInfoDictionaryKey: "KeychainAccessGroup") as? String

        #if DEVELOPER_ID && !DEBUG
            updater = AppUpdater.standard(info: bundle.infoDictionary, defaults: defaults)
        #else
            updater = nil
        #endif

        #if DEBUG
            // A Debug build signs in with the key from `MARFA_API_URL` and `MARFA_API_KEY`, so it reaches no keychain.
            do {
                connection = try Connection.fromEnvironment(environment, stores: stores)
                if connection == nil {
                    problem = "Set MARFA_API_URL and MARFA_API_KEY in the scheme's environment, then run again."
                }
            } catch {
                problem = error.localizedDescription
            }
        #else
            if let last = defaults.string(forKey: Self.lastAddressKey) {
                _ = connect(to: last)
            }
        #endif
    }

    /// Closes the Marfa and forgets its address, so a Release build asks for one again.
    func disconnect() async {
        await connection?.close()
        connection = nil
        defaults.removeObject(forKey: Self.lastAddressKey)
    }

    private var stores: StoreLocation {
        StoreLocation.applicationSupport(bundleIdentifier: bundleIdentifier)
    }

    #if !DEBUG
        /// What the app asks the Marfa for at sign-in: read access to content, which is enough to show it.
        ///
        /// To look after the owner's whole Marfa, as an owner's app does, change this line to
        /// `.owner(name: bundleDisplayName, redirect: redirect)`, which asks for `OwnerAccess`.
        private func client(redirect: URL?) -> Authorization.Client {
            Authorization.Client(name: bundleDisplayName, redirect: redirect, scopes: ["content:read"])
        }

        private var bundleDisplayName: String {
            Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? bundleIdentifier
        }

        /// Makes the connection to the Marfa at `text`, remembers the address and starts opening it.
        ///
        /// - Returns: Whether `text` is an address the app can use.
        @discardableResult
        func connect(to text: String) -> Bool {
            guard let address = Self.address(from: text),
                let redirect = AppKeychain.redirect(bundleIdentifier: bundleIdentifier)
            else { return false }
            defaults.set(address.absoluteString, forKey: Self.lastAddressKey)
            let connection = Connection(
                address: address,
                method: .browser(
                    client(redirect: redirect),
                    keychain: AppKeychain.keychain(accessGroup: keychainAccessGroup),
                    service: bundleIdentifier),
                stores: stores)
            self.connection = connection
            Task { await connection.open() }
            return true
        }
    #endif

    /// The address a person typed, with `https://` added when they left the scheme out.
    static func address(from text: String) -> URL? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let withScheme = trimmed.contains("://") ? trimmed : "https://\(trimmed)"
        guard let url = URL(string: withScheme), let host = url.host, !host.isEmpty,
            url.scheme == "https" || url.scheme == "http"
        else { return nil }
        return url
    }
}
