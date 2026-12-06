import XCTest
@testable import SwirlKit

/// Tests of the wire-level helpers. These need no server.
final class WireTests: XCTestCase {
    private func item(_ path: String) -> FileItem? {
        FileItem(message: WiredMessage(code: 410, fields: [path, "0", "1"]))
    }

    func testListingPathsThatNameAnItem() {
        XCTAssertEqual(item("/Uploads/a.txt")?.name, "a.txt")
        XCTAssertEqual(item("/Uploads/..hidden")?.name, "..hidden")
        XCTAssertEqual(item("/Uploads/a..b/c.")?.name, "c.")
        XCTAssertEqual(item("/Folder/")?.name, "Folder")
    }

    /// Whatever name an accepted item has, appending it to a folder gives a
    /// direct child of that folder.
    func testAcceptedNamesStayInTheFolder() {
        let folder = URL(fileURLWithPath: "/tmp/downloads/Cool", isDirectory: true).standardizedFileURL
        let names = ["...", ".. ", " ..", "~", "~root", "a:b", "..\\..\\x", "%2e%2e", "a%2Fb", "\u{FF0E}\u{FF0E}", "..\u{2215}x",
                     "..\u{301}", "\u{2F}\u{301}x", "x\u{600}\u{2F}..x", "..\u{2F}\u{301}a"]
        for name in names {
            guard let item = item("/Cool/" + name) else { continue }
            let local = folder.appendingPathComponent(item.name).standardizedFileURL
            XCTAssertEqual(local.deletingLastPathComponent().path, folder.path, "\(name.debugDescription) left the folder")
            XCTAssertFalse(item.name.utf8.contains(UInt8(ascii: "/")))
        }
    }

    func testListingPathsThatCouldLeaveTheDownloadFolder() {
        for path in ["/Cool/..", "/Cool/../..", "/Cool/../../Library", "/..", "..", "/Cool/.", "/./x", "/", "", "//", "/a\0b"] {
            XCTAssertNil(item(path), "accepted \(path.debugDescription)")
        }
    }

    /// A "/" next to a combining mark or a prepending character is one
    /// Character that isn't "/", but still a separator on disk.
    func testSeparatorsHiddenInACharacter() {
        for path in ["/Cool/..\u{2F}\u{301}", "/Cool/a\u{600}/..", "/Cool/..\u{2F}\u{301}a\u{600}\u{2F}.."] {
            XCTAssertNil(item(path), "accepted \(path.debugDescription)")
        }
        let odd = item("/Cool/x\u{2F}\u{301}y\u{600}/z")
        XCTAssertEqual(odd?.name, "z")
        XCTAssertEqual(WiredPath.parent("/Cool/x\u{2F}\u{301}y\u{600}/z"), "/Cool/x/\u{301}y\u{600}")
        XCTAssertEqual(WiredPath.components("/a//b/"), ["a", "b"])
    }
}
