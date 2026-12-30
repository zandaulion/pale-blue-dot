import Foundation
import GlobeCore

let hour: Int64 = 3_600_000

func isoDay(_ ms: Int64) -> String {
    String(ISO8601DateFormatter().string(from: Date(timeIntervalSince1970: Double(ms) / 1000)).prefix(10))
}

/// A file the Android app bundles, read in place so there is only one copy.
func asset(_ name: String) throws -> Data {
    var root = URL(fileURLWithPath: #filePath)
    for _ in 0..<5 { root.deleteLastPathComponent() }
    return try Data(contentsOf: root.appendingPathComponent("app/src/main/assets/" + name))
}

let catalog = try! EclipseCatalog.parse(String(decoding: asset("eclipses_v1.tsv"), as: UTF8.self))
let solar = catalog.filter { $0.kind == .solar }
let lunar = catalog.filter { $0.kind == .lunar }

/// Rows written by the Android code (ios/tools/reference/generate.sh).
func fixture(_ name: String) throws -> [[String]] {
    let file = Bundle.module.url(forResource: name, withExtension: "tsv", subdirectory: "Fixtures")!
    return try String(contentsOf: file, encoding: .utf8).split(separator: "\n")
        .map { $0.split(separator: "\t", omittingEmptySubsequences: false).map(String.init) }
}
