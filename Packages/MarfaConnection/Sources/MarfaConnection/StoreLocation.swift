import Foundation

/// Where an app keeps its working copy of each Marfa it has opened.
///
/// A copy is named by the ID of the Marfa instance, never by its address, so a Marfa that moves to another address finds
/// its copy and two addresses of one Marfa share one.
public struct StoreLocation: Sendable, Hashable {
    /// Why a store cannot be placed.
    public enum Failure: Error, Hashable, CustomStringConvertible {
        /// The instance ID is not a lowercase UUID, which a path can safely carry.
        case invalidInstanceID

        public var description: String {
            switch self {
            case .invalidInstanceID: "The Marfa gave an instance ID that is not a lowercase UUID."
            }
        }
    }

    /// What the app remembers about a Marfa it has opened, so it can open the copy before the network answers.
    public struct KnownInstance: Codable, Sendable, Hashable {
        /// The instance ID, which names the working copy's folder.
        public var id: String
        /// The name the Marfa gave itself when last asked.
        public var name: String

        public init(id: String, name: String) {
            self.id = id
            self.name = name
        }
    }

    /// The folder that holds one folder for each instance, and the file that names the instance at each address.
    public let root: URL

    public init(root: URL) {
        self.root = root
    }

    /// The `Marfas` folder in the app's Application Support folder, named by `bundleIdentifier`.
    public static func applicationSupport(bundleIdentifier: String) -> StoreLocation {
        let support = URL.applicationSupportDirectory
        return StoreLocation(
            root: support.appending(path: bundleIdentifier, directoryHint: .isDirectory)
                .appending(path: "Marfas", directoryHint: .isDirectory))
    }

    /// The store file of the instance `instanceID`, with its folder made.
    public func store(forInstance instanceID: String) throws -> URL {
        guard Self.isInstanceID(instanceID) else { throw Failure.invalidInstanceID }
        let folder = root.appending(path: instanceID, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder.appending(path: "store.sqlite", directoryHint: .notDirectory)
    }

    private var knownFile: URL { root.appending(path: "known-instances.json", directoryHint: .notDirectory) }

    /// The instance an earlier sign-in to `address` found there, or `nil` when there is none or the file cannot be read.
    ///
    /// The address is matched by its origin: its scheme, host and port.
    public func knownInstance(at address: URL) -> KnownInstance? {
        guard let origin = Self.origin(of: address), let found = readKnown()[origin],
            Self.isInstanceID(found.id)
        else { return nil }
        return found
    }

    /// Keeps `instance` as the one at `address`, replacing the file in one step so a crash leaves the old one whole.
    public func remember(_ instance: KnownInstance, at address: URL) throws {
        guard Self.isInstanceID(instance.id) else { throw Failure.invalidInstanceID }
        guard let origin = Self.origin(of: address) else { return }
        var known = readKnown()
        known[origin] = instance
        try writeKnown(known)
    }

    /// Forgets the instance at `address`, so the next open asks the Marfa which one it is.
    public func forget(address: URL) throws {
        guard let origin = Self.origin(of: address) else { return }
        var known = readKnown()
        guard known.removeValue(forKey: origin) != nil else { return }
        try writeKnown(known)
    }

    private func readKnown() -> [String: KnownInstance] {
        guard let data = try? Data(contentsOf: knownFile),
            let known = try? JSONDecoder().decode([String: KnownInstance].self, from: data)
        else { return [:] }
        return known
    }

    private func writeKnown(_ known: [String: KnownInstance]) throws {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .prettyPrinted]
        try encoder.encode(known).write(to: knownFile, options: .atomic)
    }

    /// `scheme://host[:port]`, lowercased, with the scheme's default port left out.
    static func origin(of address: URL) -> String? {
        guard let scheme = address.scheme?.lowercased(), ["http", "https"].contains(scheme),
            let host = address.host(percentEncoded: false)?.lowercased(), !host.isEmpty
        else { return nil }
        let shown = host.contains(":") ? "[\(host)]" : host
        switch (scheme, address.port) {
        case (_, nil), ("http", 80), ("https", 443): return "\(scheme)://\(shown)"
        case (_, let port?): return "\(scheme)://\(shown):\(port)"
        }
    }

    static func isInstanceID(_ text: String) -> Bool {
        let bytes = Array(text.utf8)
        guard bytes.count == 36 else { return false }
        return bytes.enumerated().allSatisfy { index, byte in
            switch index {
            case 8, 13, 18, 23: byte == UInt8(ascii: "-")
            default:
                (UInt8(ascii: "0")...UInt8(ascii: "9")).contains(byte)
                    || (UInt8(ascii: "a")...UInt8(ascii: "f")).contains(byte)
            }
        }
    }
}
