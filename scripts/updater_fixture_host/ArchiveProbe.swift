import Foundation

// An offline launch reads the synthetic state from the profile for this bundle.
let bundle = Bundle.main
let identifier = bundle.bundleIdentifier!
let profile = FileManager.default.homeDirectoryForCurrentUser
    .appendingPathComponent("Library/Application Support/\(identifier)/marker")
#if UPDATED
let binary = "updated"
#else
let binary = "original"
#endif
let result = ["identifier": identifier, "binary": binary,
              "version": bundle.object(forInfoDictionaryKey: "CFBundleVersion") as! String,
              "marker": try String(contentsOf: profile, encoding: .utf8)]
FileHandle.standardOutput.write(try JSONEncoder().encode(result))
