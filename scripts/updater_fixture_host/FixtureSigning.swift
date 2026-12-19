import CryptoKit
import Foundation

// Compiled as a separate disposable executable. No persistent key or Keychain.
struct Request: Decodable {
    let payload: Data
    let feed: String?
    let publicKey: Data?
    let signature: Data?
}

struct SignedFeed: Encodable {
    let publicKey: Data
    let appcast: Data
}

// Supply the same disposable seed to generate_appcast over stdin only.
if CommandLine.arguments.contains("--public-key") {
    let key = try Curve25519.Signing.PrivateKey(rawRepresentation: FileHandle.standardInput.readDataToEndOfFile())
    print(key.publicKey.rawRepresentation.base64EncodedString())
    exit(0)
}

// For archives, the embedded public key must be known before packaging.
let archiveKey = CommandLine.arguments.contains("--archive") ? Curve25519.Signing.PrivateKey() : nil
if let archiveKey {
    let line = archiveKey.publicKey.rawRepresentation.base64EncodedString() + "\n"
    FileHandle.standardOutput.write(Data(line.utf8))
}
let request = try JSONDecoder().decode(Request.self, from: FileHandle.standardInput.readDataToEndOfFile())
if let feed = request.feed {
    let key = archiveKey ?? Curve25519.Signing.PrivateKey()
    let enclosure = try key.signature(for: request.payload).base64EncodedString()
    let xml = feed.replacingOccurrences(of: "__PAYLOAD_SIGNATURE__", with: enclosure)
    var bytes = Data(xml.utf8)
    // Sparkle 2.10 common_cli/Signing.swift signs everything before this comment.
    let signature = try key.signature(for: bytes).base64EncodedString()
    let trailer = "<!-- sparkle-signatures:\nedSignature: \(signature)\nlength: \(bytes.count)\n-->\n"
    bytes.append(contentsOf: trailer.utf8)
    let result = SignedFeed(publicKey: key.publicKey.rawRepresentation, appcast: bytes)
    FileHandle.standardOutput.write(try JSONEncoder().encode(result))
} else if let raw = request.publicKey, let signature = request.signature {
    let key = try Curve25519.Signing.PublicKey(rawRepresentation: raw)
    print(key.isValidSignature(signature, for: request.payload) ? "valid" : "invalid")
} else {
    exit(2)
}
