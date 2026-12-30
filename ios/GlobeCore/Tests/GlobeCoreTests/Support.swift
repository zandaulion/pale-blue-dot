import Foundation
import GlobeCore

let hour: Int64 = 3_600_000

func isoDay(_ ms: Int64) -> String {
    String(ISO8601DateFormatter().string(from: Date(timeIntervalSince1970: Double(ms) / 1000)).prefix(10))
}

/// The catalogue the Android app bundles, read in place so there is only one copy.
let catalog: [EclipseCatalog.Eclipse] = {
    var root = URL(fileURLWithPath: #filePath)
    for _ in 0..<5 { root.deleteLastPathComponent() }
    let file = root.appendingPathComponent("app/src/main/assets/eclipses_v1.tsv")
    return try! EclipseCatalog.parse(String(contentsOf: file, encoding: .utf8))
}()
let solar = catalog.filter { $0.kind == .solar }
let lunar = catalog.filter { $0.kind == .lunar }

/// Rows written by the Android code (ios/tools/reference/generate.sh).
func fixture(_ name: String) throws -> [[String]] {
    let file = Bundle.module.url(forResource: name, withExtension: "tsv", subdirectory: "Fixtures")!
    return try String(contentsOf: file, encoding: .utf8).split(separator: "\n")
        .map { $0.split(separator: "\t", omittingEmptySubsequences: false).map(String.init) }
}
