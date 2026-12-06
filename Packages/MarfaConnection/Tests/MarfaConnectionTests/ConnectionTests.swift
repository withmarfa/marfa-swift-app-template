import Foundation
import Marfa
import MarfaTesting
import Synchronization
import Testing

@testable import MarfaConnection

/// What the stand-ins for the Marfa and the disk were asked.
private final class Calls: Sendable {
    private let describes = Mutex(0)
    private let stores = Mutex<[URL]>([])

    var describeCount: Int { describes.withLock { $0 } }
    var storesOpened: [URL] { stores.withLock { $0 } }

    func services(instanceID: String) -> Connection.Services {
        Connection.Services(
            describe: { [self] _ in
                describes.withLock { $0 += 1 }
                return InstanceDescription(
                    name: "Home", version: "0.0.1", instanceId: instanceID, contract: 1, features: [])
            },
            openCopy: { [self] store, _ in
                stores.withLock { $0.append(store) }
                return WorkingCopy.fake().copy
            })
    }
}

private let firstInstance = "0b8a1c2e-5d3f-4a6b-9c7d-1e2f3a4b5c6d"
private let address = URL(string: "https://marfa.example.com")!

private func temporaryRoot() -> StoreLocation {
    StoreLocation(root: FileManager.default.temporaryDirectory.appending(path: "connection-tests-\(UUID().uuidString)"))
}

@MainActor
struct ConnectionTests {
    @Test func opensTheCopyAtAStoreNamedByTheInstanceID() async throws {
        let calls = Calls()
        let stores = temporaryRoot()
        let connection = Connection(
            address: address, method: .key("a-key"), stores: stores, services: calls.services(instanceID: firstInstance)
        )

        await connection.open()

        guard case .open(let instance, _) = connection.state else {
            Issue.record("The connection is \(connection.state), not open.")
            return
        }
        #expect(instance.id == firstInstance)
        #expect(instance.name == "Home")
        #expect(instance.address == address)
        #expect(calls.storesOpened == [stores.root.appending(path: "\(firstInstance)/store.sqlite")])
        await connection.close()
    }

    @Test func twoAddressesOfOneMarfaShareOneStore() async throws {
        let calls = Calls()
        let stores = temporaryRoot()
        for host in ["https://marfa.example.com", "https://elsewhere.example.org"] {
            let connection = Connection(
                address: URL(string: host)!, method: .key("a-key"), stores: stores,
                services: calls.services(instanceID: firstInstance))
            await connection.open()
            await connection.close()
        }
        #expect(Set(calls.storesOpened).count == 1)
    }

    @Test func twoConnectionsAreOpenAtOnceInStoresOfTheirOwn() async throws {
        let stores = temporaryRoot()
        let other = "7c6b5a49-3827-4165-8493-a2b1c0d9e8f7"
        let calls = Calls()
        let first = Connection(
            address: address, method: .key("a-key"), stores: stores, services: calls.services(instanceID: firstInstance)
        )
        let second = Connection(
            address: URL(string: "https://other.example.com")!, method: .key("another-key"), stores: stores,
            services: calls.services(instanceID: other))
        await first.open()
        await second.open()
        #expect(Set(calls.storesOpened).count == 2)
        await first.close()
        await second.close()
    }

    @Test(arguments: ["", "../escape", "ABCDEF12-0000-0000-0000-000000000000", "not-a-uuid", firstInstance + "x"])
    func anInstanceIDThatIsNotALowercaseUUIDOpensNothing(instanceID: String) async throws {
        let calls = Calls()
        let connection = Connection(
            address: address, method: .key("a-key"), stores: temporaryRoot(),
            services: calls.services(instanceID: instanceID))

        await connection.open()

        guard case .failed = connection.state else {
            Issue.record("The connection is \(connection.state), not failed.")
            return
        }
        #expect(calls.storesOpened.isEmpty)
    }

    @Test func aBrowserConnectionWithNoKeptSignInAsksForOneAndReachesNoServer() async throws {
        let calls = Calls()
        let client = Authorization.Client(
            name: "Test", redirect: AppKeychain.redirect(bundleIdentifier: "com.example.test"), scopes: ["content:read"]
        )
        let connection = Connection(
            address: address,
            method: .browser(client, keychain: MemoryKeychain().keychain, service: "com.example.test"),
            stores: temporaryRoot(), services: calls.services(instanceID: firstInstance))

        await connection.open()

        guard case .needsSignIn = connection.state else {
            Issue.record("The connection is \(connection.state), not waiting for a sign-in.")
            return
        }
        #expect(calls.describeCount == 0)
    }

    @Test func theEnvironmentNamesAConnectionOnlyWhenBothVariablesAreSet() throws {
        let stores = temporaryRoot()
        #expect(try Connection.fromEnvironment([:], stores: stores) == nil)
        #expect(throws: Server.EnvironmentError.self) {
            try Connection.fromEnvironment(["MARFA_API_URL": "https://marfa.example.com"], stores: stores)
        }
        let connection = try Connection.fromEnvironment(
            ["MARFA_API_URL": "https://marfa.example.com", "MARFA_API_KEY": "a-key"], stores: stores)
        #expect(connection?.address == URL(string: "https://marfa.example.com"))
    }
}

struct KeychainChoiceTests {
    @Test func noGroupMeansTheDefaultKeychain() {
        #expect(AppKeychain.keychain(accessGroup: nil) == .system)
        #expect(AppKeychain.keychain(accessGroup: "") == .system)
        #expect(AppKeychain.keychain(accessGroup: "  ") == .system)
    }

    @Test func aGroupMeansTheDataProtectionKeychainInThatGroup() {
        let group = "ABCDE12345.com.example.test"
        #expect(AppKeychain.keychain(accessGroup: group) != .system)
        #expect(AppKeychain.keychain(accessGroup: group) == Keychain(accessGroup: group))
        #expect(AppKeychain.keychain(accessGroup: " \(group)\n") == Keychain(accessGroup: group))
    }

    @Test func theRedirectIsTheBundleIdentifierAsAScheme() {
        #expect(
            AppKeychain.redirect(bundleIdentifier: "com.example.test")?.absoluteString == "com.example.test:/callback")
        #expect(AppKeychain.redirect(bundleIdentifier: "com.example.test")?.scheme == "com.example.test")
    }
}
