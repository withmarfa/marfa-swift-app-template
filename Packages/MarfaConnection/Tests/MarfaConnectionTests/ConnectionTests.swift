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
    private let answer: Mutex<Result<InstanceDescription, any Error>>

    init(instanceID: String = firstInstance, name: String = "Home") {
        answer = Mutex(.success(Self.description(instanceID: instanceID, name: name)))
    }

    var describeCount: Int { describes.withLock { $0 } }
    var storesOpened: [URL] { stores.withLock { $0 } }

    static func description(instanceID: String, name: String) -> InstanceDescription {
        InstanceDescription(name: name, version: "0.0.1", instanceId: instanceID, contract: 1, features: [])
    }

    /// What the Marfa answers from now on.
    func answers(_ result: Result<InstanceDescription, any Error>) {
        answer.withLock { $0 = result }
    }

    func services(openCopy failure: (any Error)? = nil) -> Connection.Services {
        Connection.Services(
            describe: { [self] _ in
                describes.withLock { $0 += 1 }
                return try answer.withLock { $0 }.get()
            },
            openCopy: { [self] store, _ in
                if let failure { throw failure }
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
            address: address, method: .key("a-key"), stores: stores, services: calls.services()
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
                services: calls.services())
            await connection.open()
            await connection.close()
        }
        #expect(Set(calls.storesOpened).count == 1)
    }

    @Test func twoConnectionsAreOpenAtOnceInStoresOfTheirOwn() async throws {
        let stores = temporaryRoot()
        let other = "7c6b5a49-3827-4165-8493-a2b1c0d9e8f7"
        let firstCalls = Calls()
        let secondCalls = Calls(instanceID: other)
        let first = Connection(address: address, method: .key("a-key"), stores: stores, services: firstCalls.services())
        let second = Connection(
            address: URL(string: "https://other.example.com")!, method: .key("another-key"), stores: stores,
            services: secondCalls.services())
        await first.open()
        await second.open()
        #expect(Set(firstCalls.storesOpened + secondCalls.storesOpened).count == 2)
        await first.close()
        await second.close()
    }

    @Test(arguments: ["", "../escape", "ABCDEF12-0000-0000-0000-000000000000", "not-a-uuid", firstInstance + "x"])
    func anInstanceIDThatIsNotALowercaseUUIDOpensNothing(instanceID: String) async throws {
        let calls = Calls(instanceID: instanceID)
        let connection = Connection(
            address: address, method: .key("a-key"), stores: temporaryRoot(),
            services: calls.services())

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
            stores: temporaryRoot(), services: calls.services())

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

private let otherInstance = "7c6b5a49-3827-4165-8493-a2b1c0d9e8f7"
private let offline = URLError(.notConnectedToInternet)

@MainActor
struct OpeningOfflineTests {
    /// A first open that reaches the Marfa, so the app remembers it, and then closes.
    private func openOnce(_ stores: StoreLocation) async {
        let connection = Connection(
            address: address, method: .key("a-key"), stores: stores, services: Calls().services())
        await connection.open()
        await connection.close()
    }

    @Test func aMarfaTheAppKnowsOpensAtOnceWhileTheNetworkIsDown() async throws {
        let stores = temporaryRoot()
        await openOnce(stores)
        let calls = Calls()
        calls.answers(.failure(offline))
        let connection = Connection(address: address, method: .key("a-key"), stores: stores, services: calls.services())

        await connection.open()

        guard case .open(let instance, _) = connection.state else {
            Issue.record("The connection is \(connection.state), not open.")
            return
        }
        #expect(instance.id == firstInstance)
        #expect(instance.name == "Home")
        #expect(calls.storesOpened == [stores.root.appending(path: "\(firstInstance)/store.sqlite")])
        await connection.settled()
        guard case .open = connection.state else {
            Issue.record("The connection is \(connection.state), not open, after the Marfa failed to answer.")
            return
        }
        await connection.close()
    }

    @Test func aMarfaTheAppKnowsOpensBeforeItAnswers() async throws {
        let stores = temporaryRoot()
        await openOnce(stores)
        let calls = Calls()
        let connection = Connection(address: address, method: .key("a-key"), stores: stores, services: calls.services())

        await connection.open()
        #expect(calls.storesOpened.count == 1)
        await connection.settled()

        #expect(calls.describeCount == 1)
        await connection.close()
    }

    @Test func theFirstOpenOfAMarfaFailsPlainlyWhileTheNetworkIsDown() async throws {
        let calls = Calls()
        calls.answers(.failure(offline))
        let stores = temporaryRoot()
        let connection = Connection(address: address, method: .key("a-key"), stores: stores, services: calls.services())

        await connection.open()

        guard case .failed(let reason) = connection.state else {
            Issue.record("The connection is \(connection.state), not failed.")
            return
        }
        #expect(reason.contains("marfa.example.com"))
        #expect(reason.contains("has not opened"))
        #expect(calls.storesOpened.isEmpty)
        #expect(stores.knownInstance(at: address) == nil)
    }

    @Test func aMarfaThatGaveItsNameLaterIsShownByTheNewName() async throws {
        let stores = temporaryRoot()
        await openOnce(stores)
        let calls = Calls(name: "Office")
        let connection = Connection(address: address, method: .key("a-key"), stores: stores, services: calls.services())

        await connection.open()
        await connection.settled()

        guard case .open(let instance, _) = connection.state else {
            Issue.record("The connection is \(connection.state), not open.")
            return
        }
        #expect(instance.name == "Office")
        #expect(stores.knownInstance(at: address)?.name == "Office")
        await connection.close()
    }

    @Test func aDifferentMarfaAtTheAddressClosesTheCopyAndSaysSo() async throws {
        let stores = temporaryRoot()
        await openOnce(stores)
        let calls = Calls(instanceID: otherInstance)
        let connection = Connection(address: address, method: .key("a-key"), stores: stores, services: calls.services())

        await connection.open()
        await connection.settled()

        guard case .failed(let reason) = connection.state else {
            Issue.record("The connection is \(connection.state), not failed.")
            return
        }
        #expect(reason.contains("different Marfa"))
        #expect(calls.storesOpened == [stores.root.appending(path: "\(firstInstance)/store.sqlite")])

        // The address is forgotten, so trying again opens the Marfa that is there now.
        await connection.open()
        guard case .open(let instance, _) = connection.state else {
            Issue.record("The connection is \(connection.state), not open, after trying again.")
            return
        }
        #expect(instance.id == otherInstance)
        #expect(calls.storesOpened.last == stores.root.appending(path: "\(otherInstance)/store.sqlite"))
        await connection.close()
    }

    @Test func openingAnOpenConnectionChangesNothing() async throws {
        let calls = Calls()
        let connection = Connection(
            address: address, method: .key("a-key"), stores: temporaryRoot(), services: calls.services())
        await connection.open()
        await connection.open()
        #expect(calls.storesOpened.count == 1)
        #expect(calls.describeCount == 1)
        await connection.close()
    }

    @Test func theRememberedAddressIsMatchedByItsOrigin() throws {
        let stores = temporaryRoot()
        let spelled = try #require(URL(string: "https://Marfa.Example.com:443/path"))
        let plain = try #require(URL(string: "http://marfa.example.com"))
        let otherPort = try #require(URL(string: "https://marfa.example.com:8443"))
        try stores.remember(.init(id: firstInstance, name: "Home"), at: spelled)
        #expect(stores.knownInstance(at: address)?.id == firstInstance)
        #expect(stores.knownInstance(at: plain) == nil)
        #expect(stores.knownInstance(at: otherPort) == nil)
    }

    @Test func aRememberedFileThatCannotBeReadIsAnUnknownMarfa() throws {
        let stores = temporaryRoot()
        try FileManager.default.createDirectory(at: stores.root, withIntermediateDirectories: true)
        try Data("not json".utf8).write(to: stores.root.appending(path: "known-instances.json"))
        #expect(stores.knownInstance(at: address) == nil)
        try stores.remember(.init(id: firstInstance, name: "Home"), at: address)
        #expect(stores.knownInstance(at: address)?.name == "Home")
    }

    @Test func aRememberedIDThatIsNotALowercaseUUIDIsNotKept() throws {
        let stores = temporaryRoot()
        #expect(throws: StoreLocation.Failure.invalidInstanceID) {
            try stores.remember(.init(id: "../escape", name: "Home"), at: address)
        }
    }
}

@MainActor
struct SigningInTests {
    private static let service = "com.example.test"
    private static let loopback = URL(string: "http://127.0.0.1:9")!

    private func browserConnection(_ calls: Calls, keychain: MemoryKeychain) -> Connection {
        let client = Authorization.Client(
            name: "Test", redirect: AppKeychain.redirect(bundleIdentifier: Self.service), scopes: ["content:read"])
        return Connection(
            address: Self.loopback, method: .browser(client, keychain: keychain.keychain, service: Self.service),
            stores: temporaryRoot(), services: calls.services())
    }

    @Test func aKeptSignInOpensTheCopy() async throws {
        let calls = Calls()
        let keychain = MemoryKeychain()
        _ = try keychain.signIn(to: Self.loopback, service: Self.service)
        let connection = browserConnection(calls, keychain: keychain)

        await connection.open()

        guard case .open = connection.state else {
            Issue.record("The connection is \(connection.state), not open.")
            return
        }
        #expect(calls.storesOpened.count == 1)
        await connection.close()
    }

    @Test func signingInOpensTheCopy() async throws {
        let calls = Calls()
        let keychain = MemoryKeychain()
        let connection = browserConnection(calls, keychain: keychain)
        await connection.open()

        await connection.signIn { _ in try keychain.signIn(to: Self.loopback, service: Self.service) }

        guard case .open = connection.state else {
            Issue.record("The connection is \(connection.state), not open.")
            return
        }
        await connection.close()
    }

    @Test func aSignInTheBrowserCancelsAsksAgain() async throws {
        let connection = browserConnection(Calls(), keychain: MemoryKeychain())
        await connection.open()

        await connection.signIn { _ in throw SignInError.canceled }

        guard case .needsSignIn = connection.state else {
            Issue.record("The connection is \(connection.state), not waiting for a sign-in.")
            return
        }
    }

    @Test func aSignInTheServerRefusesFailsWithItsReason() async throws {
        let connection = browserConnection(Calls(), keychain: MemoryKeychain())
        await connection.open()

        await connection.signIn { _ in throw SignInError.denied }

        guard case .failed(let reason) = connection.state else {
            Issue.record("The connection is \(connection.state), not failed.")
            return
        }
        #expect(reason == SignInError.denied.description)
    }

    @Test func aSignInThatIsGoneByOpeningAsksForOne() async throws {
        let calls = Calls()
        let connection = Connection(
            address: address, method: .key("a-key"), stores: temporaryRoot(),
            services: calls.services(openCopy: SignInError.notSignedIn))

        await connection.open()

        guard case .needsSignIn = connection.state else {
            Issue.record("The connection is \(connection.state), not waiting for a sign-in.")
            return
        }
    }

    @Test func signingOutClosesTheCopyAndEndsTheSignIn() async throws {
        let keychain = MemoryKeychain()
        _ = try keychain.signIn(to: Self.loopback, service: Self.service)
        let connection = browserConnection(Calls(), keychain: keychain)
        await connection.open()

        await connection.signOut()

        guard case .needsSignIn = connection.state else {
            Issue.record("The connection is \(connection.state), not waiting for a sign-in.")
            return
        }
        let client = Authorization.Client(name: "Test", redirect: nil, scopes: [])
        let kept = try Authorization(
            server: Self.loopback, client: client, keychain: keychain.keychain, service: Self.service)
        #expect(try kept.credential() == nil)
    }

    @Test func signingOutBeforeOpeningEndsTheSignIn() async throws {
        let keychain = MemoryKeychain()
        _ = try keychain.signIn(to: Self.loopback, service: Self.service)
        let connection = browserConnection(Calls(), keychain: keychain)

        await connection.signOut()

        guard case .needsSignIn = connection.state else {
            Issue.record("The connection is \(connection.state), not waiting for a sign-in.")
            return
        }
    }

    @Test func aKeyConnectionHasNothingToSignOutOf() async throws {
        let connection = Connection(
            address: address, method: .key("a-key"), stores: temporaryRoot(), services: Calls().services())
        await connection.open()

        await connection.signOut()

        guard case .idle = connection.state else {
            Issue.record("The connection is \(connection.state), not idle.")
            return
        }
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
