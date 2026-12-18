import Foundation
import XCTest
@testable import ApelinCore

final class FilzaURLTests: XCTestCase {
    func testViewURLPreservesAbsolutePathAndEncodesReservedCharacters() throws {
        let path = "/var/mobile/Documents/My Folder/相机?#"
        let url = try XCTUnwrap(FilzaURL.viewURL(for: path))
        XCTAssertEqual(url.scheme, "filza")
        XCTAssertEqual(url.host, "view")
        XCTAssertEqual(url.path, path)
        XCTAssertNil(URLComponents(url: url, resolvingAgainstBaseURL: false)?.query)
        XCTAssertNil(FilzaURL.viewURL(for: "relative/path"))
        XCTAssertNil(FilzaURL.viewURL(for: "/tmp/\u{0}file"))
    }
}
