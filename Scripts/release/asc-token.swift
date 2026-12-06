// Prints a short-lived App Store Connect API token, a JWT signed with the team's API key.
//
//   swift asc-token.swift <key id> <issuer id>      reads the key (a PEM private key) on standard input
//
// The token lasts ten minutes and names no scope beyond what the key's role allows. CryptoKit's ES256 signature is the
// raw 64 bytes a JWT carries, which `openssl dgst` does not give.
import CryptoKit
import Foundation

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data("::error::\(message)\n".utf8))
    exit(1)
}

func base64URL(_ data: Data) -> String {
    data.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
        .replacingOccurrences(of: "=", with: "")
}

let arguments = Array(CommandLine.arguments.dropFirst())
guard arguments.count == 2 else { fail("usage: asc-token.swift <key id> <issuer id>") }
let pem = String(decoding: FileHandle.standardInput.readDataToEndOfFile(), as: UTF8.self)
guard let key = try? P256.Signing.PrivateKey(pemRepresentation: pem) else {
    fail("The key is not a PEM P-256 private key.")
}

let now = Int(Date().timeIntervalSince1970)
let header = ["alg": "ES256", "kid": arguments[0], "typ": "JWT"]
let claims: [String: Any] = ["iss": arguments[1], "iat": now, "exp": now + 600, "aud": "appstoreconnect-v1"]
guard let headerJSON = try? JSONSerialization.data(withJSONObject: header, options: [.sortedKeys]),
    let claimsJSON = try? JSONSerialization.data(withJSONObject: claims, options: [.sortedKeys])
else { fail("The token could not be written.") }
let signingInput = "\(base64URL(headerJSON)).\(base64URL(claimsJSON))"
guard let signature = try? key.signature(for: Data(signingInput.utf8)) else { fail("The token could not be signed.") }
print("\(signingInput).\(base64URL(signature.rawRepresentation))")
