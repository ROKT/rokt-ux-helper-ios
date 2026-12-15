import XCTest
@testable import RoktUXHelper

final class RoktUXVersionTests: XCTestCase {
    func test_version_matchesReleaseVersionFile() throws {
        let versionFile = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("VERSION")
        let released = try String(contentsOf: versionFile, encoding: .utf8)
            .trimmingCharacters(in: .whitespacesAndNewlines)

        XCTAssertEqual(RoktUX.version, released)
    }
}
