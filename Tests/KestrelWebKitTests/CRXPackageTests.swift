#if canImport(CryptoKit) && canImport(Security)
import CryptoKit
import Foundation
import Security
import XCTest
#if !KESTREL_CRX_TESTS
@testable import KestrelWebKit
#endif

final class CRXPackageTests: XCTestCase {
    // Ephemeral keys are generated in memory. No private signing key is saved.
    private struct Signer {
        let publicKey: Data
        let field: UInt64
        let sign: (Data) throws -> Data
    }

    private func ecSigner() -> Signer {
        let key = P256.Signing.PrivateKey()
        return Signer(publicKey: key.publicKey.derRepresentation, field: 3,
                      sign: { try key.signature(for: $0).derRepresentation })
    }

    private func rsaSigner() throws -> Signer {
        let key = try XCTUnwrap(SecKeyCreateRandomKey([
            kSecAttrKeyType: kSecAttrKeyTypeRSA, kSecAttrKeySizeInBits: 2048
        ] as CFDictionary, nil))
        let publicKey = try XCTUnwrap(SecKeyCopyPublicKey(key))
        let pkcs1 = try XCTUnwrap(SecKeyCopyExternalRepresentation(publicKey, nil)) as Data
        let algorithm = Data([0x30, 0x0d, 0x06, 0x09, 0x2a, 0x86, 0x48, 0x86, 0xf7, 0x0d, 0x01, 0x01, 0x01, 0x05, 0x00])
        let spki = der(0x30, algorithm + der(0x03, Data([0]) + pkcs1))
        return Signer(publicKey: spki, field: 2, sign: { message in
            try XCTUnwrap(SecKeyCreateSignature(key, .rsaSignatureMessagePKCS1v15SHA256, message as CFData, nil)) as Data
        })
    }

    private let zip = Data([0x50, 0x4b, 0x03, 0x04, 1, 2, 3, 4])

    private func package(_ signer: Signer, id: Data? = nil, archive: Data? = nil,
                         additionalSigner: Signer? = nil, extraHeader: Data = Data()) throws -> Data {
        let identity = id ?? Data(SHA256.hash(data: signer.publicKey).prefix(16))
        let signed = field(1, identity)
        let archive = archive ?? zip
        let message = Data("CRX3 SignedData\0".utf8) + le32(signed.count) + signed + archive
        func proof(_ signer: Signer) throws -> Data {
            field(signer.field, field(1, signer.publicKey) + field(2, try signer.sign(message)))
        }
        var header = try proof(signer) + field(10000, signed) + extraHeader
        if let additionalSigner { header += try proof(additionalSigner) }
        return Data("Cr24".utf8) + le32(3) + le32(header.count) + header + archive
    }

    func testECDSASignatureAndManifestIdentity() throws {
        let signer = ecSigner()
        let verified = try CRXPackage(data: package(signer))
        XCTAssertEqual(verified.archive, zip)
        XCTAssertEqual(verified.publicKey, signer.publicKey)
        let hash = SHA256.hash(data: signer.publicKey)
        let expected = hash.prefix(16).map { String(format: "%02x", $0) }.joined()
            .map { String(UnicodeScalar(97 + Int(String($0), radix: 16)!)!) }.joined()
        XCTAssertEqual(verified.extensionID, expected)
        let manifest = try verified.manifestPreservingIdentity(Data(#"{"manifest_version":3,"name":"Fixture","version":"1"}"#.utf8))
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: manifest) as? [String: Any])
        XCTAssertEqual(object["key"] as? String, signer.publicKey.base64EncodedString())
        XCTAssertEqual(object["name"] as? String, "Fixture")
        XCTAssertNoThrow(try verified.manifestPreservingIdentity(manifest))
    }

    func testRSASignatureAndMultipleProofs() throws {
        let signer = try rsaSigner()
        let verified = try CRXPackage(data: package(signer, additionalSigner: ecSigner()))
        XCTAssertEqual(verified.publicKey, signer.publicKey)
    }

    func testVerifiedArchiveSurvivesChangesToFileBackedInput() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        let bytes = try package(ecSigner())
        try bytes.write(to: url)
        let mapped = try Data(contentsOf: url, options: .alwaysMapped)
        let verified = try CRXPackage(data: mapped)
        let writer = try FileHandle(forWritingTo: url)
        defer { try? writer.close() }
        try writer.seek(toOffset: UInt64(bytes.count - 1))
        try writer.write(contentsOf: Data([0xff]))
        try writer.synchronize()
        XCTAssertEqual(verified.archive, zip)
        XCTAssertThrowsError(try CRXPackage(data: Data(contentsOf: url)))
    }

    func testTamperedArchiveAndSignatureAreRejected() throws {
        let original = try package(ecSigner())
        var tampered = original
        tampered[tampered.count - 1] ^= 1
        XCTAssertThrowsError(try CRXPackage(data: tampered))
        // Change a byte in the first proof's signature, preserving its key.
        let signer = ecSigner()
        let signed = field(1, Data(SHA256.hash(data: signer.publicKey).prefix(16)))
        let message = Data("CRX3 SignedData\0".utf8) + le32(signed.count) + signed + zip
        var signature = try signer.sign(message)
        signature[signature.count - 1] ^= 1
        let header = field(3, field(1, signer.publicKey) + field(2, signature)) + field(10000, signed)
        XCTAssertThrowsError(try CRXPackage(data: Data("Cr24".utf8) + le32(3) + le32(header.count) + header + zip))
    }

    func testSignedIdentityMismatchAndConflictingManifestAreRejected() throws {
        let signer = ecSigner()
        XCTAssertThrowsError(try CRXPackage(data: package(signer, id: Data(repeating: 0, count: 16))))
        let verified = try CRXPackage(data: package(signer))
        for manifest in [#"{"key":"YWJj"}"#, #"{"key":4}"#, "[]"] {
            XCTAssertThrowsError(try verified.manifestPreservingIdentity(Data(manifest.utf8)))
        }
    }

    func testMalformedHeadersAndLegacyFormatsAreRejected() throws {
        let valid = try package(ecSigner())
        for count in 0..<12 { XCTAssertThrowsError(try CRXPackage(data: Data(valid.prefix(count)))) }
        for version in [2, 4] {
            XCTAssertThrowsError(try CRXPackage(data: Data("Cr24".utf8) + le32(version) + valid.dropFirst(8)))
        }
        for size in [0, 1_000_001, Int(UInt32.max)] {
            XCTAssertThrowsError(try CRXPackage(data: Data("Cr24".utf8) + le32(3) + le32(size) + zip))
        }
        for header in [Data([0]), Data(repeating: 255, count: 12), Data([0x12, 0xff, 0xff, 0x7f]), field(10000, Data([0x0b]))] {
            XCTAssertThrowsError(try CRXPackage(data: Data("Cr24".utf8) + le32(3) + le32(header.count) + header + zip))
        }
        XCTAssertThrowsError(try CRXPackage(data: zip))
        XCTAssertThrowsError(try CRXPackage(data: package(ecSigner(), archive: Data("not a zip".utf8))))
    }

    func testDuplicateAndMissingSigningFieldsAreRejected() throws {
        let signer = ecSigner()
        XCTAssertThrowsError(try CRXPackage(data: package(signer, extraHeader: field(10000, field(1, Data(repeating: 0, count: 16))))))
        let header = field(10000, field(1, Data(repeating: 0, count: 16)))
        XCTAssertThrowsError(try CRXPackage(data: Data("Cr24".utf8) + le32(3) + le32(header.count) + header + zip))
        XCTAssertThrowsError(try CRXPackage(data: package(signer, extraHeader: field(3, field(1, signer.publicKey)))))
    }

    #if !KESTREL_CRX_TESTS
    @MainActor
    func testFinderMetadataFiltering() async {
        XCTAssertTrue(BrowserExtensionHost.isFinderMetadata("__MACOSX/Example/._manifest.json"))
        XCTAssertTrue(BrowserExtensionHost.isFinderMetadata("Example/.DS_Store"))
        for path in ["../.DS_Store", "__MACOSX/../manifest.json", "/.DS_Store", "__MACOSX2/script.js", "Example/manifest.json"] {
            XCTAssertFalse(BrowserExtensionHost.isFinderMetadata(path))
        }
    }

    @MainActor
    func testOptionalSiteAccessChangesStaySeparateFromRequiredAccess() async throws {
        let old = Data(#"{"manifest_version":3,"name":"Test","optional_permissions":["tabs"]}"#.utf8)
        let new = Data(#"{"manifest_version":3,"name":"Test","permissions":["tabs"],"optional_host_permissions":["https://example.org/*"]}"#.utf8)
        let notes = try BrowserExtensionHost.changes(previous: old, current: new)
        XCTAssertTrue(notes.contains("Added: tabs"))
        XCTAssertTrue(notes.contains("Removed optional access: tabs"))
        XCTAssertTrue(notes.contains("New optional access: https://example.org/*"))
        XCTAssertFalse(notes.contains("Added: https://example.org/*"))
    }

    @MainActor
    func testMissingImportCannotSilentlyReturnOrForgetOtherApprovals() throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        let other = folder.appendingPathComponent("other")
        try FileManager.default.createDirectory(at: other, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let manifest = Data(#"{"manifest_version":3,"name":"Test","version":"1"}"#.utf8)
        try manifest.write(to: other.appendingPathComponent("manifest.json"))
        defaults.set([folder.path, other.path, other.path], forKey: BrowserExtensionHost.approvedPathsKey)
        defaults.set([folder.path], forKey: BrowserExtensionHost.disabledKey)
        XCTAssertEqual(BrowserExtensionHost.enabledPaths(defaults: defaults), [other.path])
        XCTAssertEqual(defaults.stringArray(forKey: BrowserExtensionHost.unavailableKey), [folder.path])
        try manifest.write(to: folder.appendingPathComponent("manifest.json"))
        BrowserExtensionHost.forgetRegistration(folder.path, defaults: defaults)
        XCTAssertEqual(BrowserExtensionHost.enabledPaths(defaults: defaults), [other.path])
        XCTAssertEqual(defaults.stringArray(forKey: BrowserExtensionHost.unavailableKey), [])
        XCTAssertEqual(defaults.stringArray(forKey: BrowserExtensionHost.disabledKey), [])
        XCTAssertTrue(FileManager.default.fileExists(atPath: folder.path))
    }

    @MainActor
    func testDisabledAndUpgradedLocalExtension() async throws {
        let old = Data(#"{"manifest_version":3,"name":"Test","version":"1","permissions":["storage"]}"#.utf8)
        let new = Data(#"{"manifest_version":3,"name":"Test","version":"2","permissions":["tabs"],"host_permissions":["https://example.org/*"]}"#.utf8)
        let notes = try BrowserExtensionHost.changes(previous: old, current: new)
        XCTAssertTrue(notes.contains("Added: tabs"))
        XCTAssertTrue(notes.contains("Added: https://example.org/*"))
        XCTAssertTrue(notes.contains("Removed: storage"))
        XCTAssertThrowsError(try BrowserExtensionHost.changes(previous: old, current: Data()))
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try old.write(to: folder.appendingPathComponent("manifest.json"))
        let path = folder.path
        defaults.set([path], forKey: BrowserExtensionHost.approvedPathsKey)
        defaults.set([path], forKey: BrowserExtensionHost.disabledKey)
        XCTAssertTrue(BrowserExtensionHost.commandLineSwitches(defaults: defaults).isEmpty)
        defaults.set([], forKey: BrowserExtensionHost.disabledKey)
        XCTAssertEqual(BrowserExtensionHost.enabledPaths(defaults: defaults), [path])

        // Exercise the actual managed folder only on a fresh hosted runner.
        guard ProcessInfo.processInfo.environment["GITHUB_ACTIONS"] == "true",
              ProcessInfo.processInfo.environment["RUNNER_ENVIRONMENT"] == "github-hosted" else { return }
        let host = BrowserExtensionHost.shared
        let signer = ecSigner()
        let scratch = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: scratch) }
        func stage(_ manifest: Data, using identity: Signer) async throws -> ExtensionInstallPreview {
            try manifest.write(to: scratch.appendingPathComponent("manifest.json"))
            let zip = Process()
            zip.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
            zip.currentDirectoryURL = scratch
            let archive = UUID().uuidString + ".zip"
            zip.arguments = ["-q", archive, "manifest.json"]
            try zip.run()
            zip.waitUntilExit()
            let file = scratch.appendingPathComponent("test.crx")
            try package(identity, archive: Data(contentsOf: scratch.appendingPathComponent(archive))).write(to: file)
            guard case .pendingApproval(let preview) = await host.stage(url: file) else {
                throw CocoaError(.fileReadCorruptFile)
            }
            return preview
        }
        let initial = try await stage(old, using: signer)
        try host.approve(id: initial.id, granting: ["storage"], hostPatterns: [])
        let first = try XCTUnwrap(host.installed.first { $0.path.hasSuffix(initial.id.uuidString) })
        defer { try? host.removeInstalled(path: first.path) }
        host.toggle(first)
        let other = try await stage(new, using: ecSigner())
        XCTAssertNotEqual(other.signedExtensionID, initial.signedExtensionID)
        XCTAssertTrue(other.warnings.contains { $0.contains("will install separately") })
        XCTAssertFalse(other.warnings.contains { $0.hasPrefix("Replaces version") })
        host.discard(id: other.id)
        let cancelled = try await stage(new, using: signer)
        host.discard(id: cancelled.id)
        XCTAssertThrowsError(try host.approve(id: cancelled.id, granting: ["tabs"], hostPatterns: ["https://example.org/*"]))
        XCTAssertTrue(host.installed.contains { $0.path == first.path && $0.disabled })
        let update = try await stage(new, using: signer)
        XCTAssertTrue(update.warnings.contains("Added: https://example.org/*"))
        XCTAssertFalse(update.warnings.contains { $0.contains("will install separately") })
        XCTAssertTrue(update.warnings.contains("Added: tabs"))
        XCTAssertThrowsError(try host.approve(id: update.id, granting: ["tabs"], hostPatterns: []))
        try host.approve(id: update.id, granting: ["tabs"], hostPatterns: ["https://example.org/*"])
        let last = try XCTUnwrap(host.installed.first { $0.path.hasSuffix(update.id.uuidString) })
        defer { try? host.removeInstalled(path: last.path) }
        XCTAssertTrue(last.disabled)
        XCTAssertFalse(host.installed.contains { $0.path == first.path })
        XCTAssertTrue(FileManager.default.fileExists(atPath: first.path))
        BrowserExtensionHost.removeSupersededOnLaunch()
        XCTAssertFalse(FileManager.default.fileExists(atPath: first.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: last.path))
        host.toggle(last)
        XCTAssertTrue(BrowserExtensionHost.enabledPaths().contains(last.path))
    }
    #endif

    private func le32(_ value: Int) -> Data {
        Data((0..<4).map { UInt8(truncatingIfNeeded: UInt32(value) >> ($0 * 8)) })
    }
    private func varint(_ value: UInt64) -> Data {
        var value = value
        var bytes: [UInt8] = []
        repeat {
            let byte = UInt8(value & 127); value >>= 7
            bytes.append(byte | (value > 0 ? 128 : 0))
        } while value > 0
        return Data(bytes)
    }
    private func field(_ number: UInt64, _ bytes: Data) -> Data {
        varint(number << 3 | 2) + varint(UInt64(bytes.count)) + bytes
    }
    private func der(_ tag: UInt8, _ bytes: Data) -> Data {
        let length = bytes.count < 128 ? Data([UInt8(bytes.count)])
            : Data([0x82, UInt8(bytes.count >> 8), UInt8(bytes.count & 255)])
        return Data([tag]) + length + bytes
    }

}
#endif
