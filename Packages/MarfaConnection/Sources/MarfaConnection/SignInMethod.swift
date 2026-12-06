import Foundation
import Marfa

/// How a connection signs in to its Marfa.
public enum SignInMethod: Sendable {
    /// An API key held in memory. It reaches no keychain, so a Debug build and a test use it.
    case key(String)
    /// A sign-in in the browser, kept in `keychain` under `service`.
    case browser(Authorization.Client, keychain: Keychain, service: String)
}

/// The choices that depend on how an app is signed.
public enum AppKeychain {
    /// The data protection keychain in `accessGroup` when one is given, and otherwise the user's default keychain.
    ///
    /// An app gets a group only when its entitlements name it under a provisioning profile; without that, the group's
    /// calls throw. An empty or blank group means none.
    public static func keychain(accessGroup: String?) -> Keychain {
        guard let group = accessGroup?.trimmingCharacters(in: .whitespacesAndNewlines), !group.isEmpty else {
            return .system
        }
        return Keychain(accessGroup: group)
    }

    /// The address the browser returns an approval to: the app's bundle identifier as a scheme, which the app claims in
    /// `CFBundleURLTypes`.
    public static func redirect(bundleIdentifier: String) -> URL? {
        URL(string: "\(bundleIdentifier):/callback")
    }
}
