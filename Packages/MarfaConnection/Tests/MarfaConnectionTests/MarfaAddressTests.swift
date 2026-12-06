import Foundation
import Testing

@testable import MarfaConnection

struct MarfaAddressTests {
    @Test func aBareHostGetsHTTPS() throws {
        #expect(try MarfaAddress.parse("  marfa.example.com\n") == URL(string: "https://marfa.example.com"))
        #expect(try MarfaAddress.parse("marfa.example.com:8443/") == URL(string: "https://marfa.example.com:8443/"))
    }

    @Test func anHTTPSAddressIsKept() throws {
        #expect(try MarfaAddress.parse("https://marfa.example.com") == URL(string: "https://marfa.example.com"))
    }

    @Test(arguments: [
        "http://localhost:3000", "http://127.0.0.1:8080", "http://127.1", "http://[::1]:9", "HTTP://LOCALHOST",
    ])
    func plainHTTPIsAllowedForThisMachine(text: String) throws {
        _ = try MarfaAddress.parse(text)
    }

    @Test(arguments: [
        "http://marfa.example.com", "http://192.168.1.20:3000", "http://[::ffff:127.0.0.1]",
        "http://localhost.example.com",
    ])
    func plainHTTPToAnotherMachineIsRefusedWithAReason(text: String) {
        guard case .plainHTTP(let origin) = problem(text) else {
            Issue.record("\(text) was not refused as plain http.")
            return
        }
        #expect(origin.hasPrefix("http://"))
        #expect(AddressProblem.plainHTTP(origin: origin).description.contains(origin))
    }

    @Test func textThatIsNotAnAddressIsRefused() {
        #expect(problem("") == .empty)
        #expect(problem("   ") == .empty)
        #expect(problem("ftp://marfa.example.com") == .notAnAddress)
        #expect(problem("https://") == .notAnAddress)
        #expect(problem("https://user:secret@marfa.example.com") == .notAnAddress)
        #expect(problem("not an address") == .notAnAddress)
    }

    private func problem(_ text: String) -> AddressProblem? {
        do {
            _ = try MarfaAddress.parse(text)
            return nil
        } catch {
            return error
        }
    }
}
