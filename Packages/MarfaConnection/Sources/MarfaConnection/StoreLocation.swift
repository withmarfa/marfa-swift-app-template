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

    /// The folder that holds one folder for each instance.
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
