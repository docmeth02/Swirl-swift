import XCTest
@testable import SwirlKit

/// The order in which a news reply ends up in `WiredSession.news`. Needs no server.
final class NewsOrderTests: XCTestCase {
    private func post(_ text: String, at seconds: TimeInterval?) -> NewsPost {
        NewsPost(nick: "n", date: seconds.map(Date.init(timeIntervalSince1970:)), text: text)
    }

    private func texts(_ posts: [NewsPost]) -> [String] { WiredSession.chronological(posts).map(\.text) }

    func testEitherServerOrderEndsUpOldestFirst() {
        XCTAssertEqual(texts([post("a", at: 1), post("b", at: 2), post("c", at: 3)]), ["a", "b", "c"])
        XCTAssertEqual(texts([post("c", at: 3), post("b", at: 2), post("a", at: 1)]), ["a", "b", "c"])
    }

    func testPostsInTheSameSecondKeepTheirOrder() {
        XCTAssertEqual(texts([post("a", at: 1), post("b", at: 2), post("c", at: 2), post("d", at: 3)]), ["a", "b", "c", "d"])
        XCTAssertEqual(texts([post("d", at: 3), post("c", at: 2), post("b", at: 2), post("a", at: 1)]), ["a", "b", "c", "d"])
    }

    /// Without a first date earlier than the last, the newest is assumed to come first.
    func testWhenTheDatesDoNotTellTheNewestIsAssumedFirst() {
        XCTAssertEqual(texts([post("c", at: 5), post("b", at: 5), post("a", at: 5)]), ["a", "b", "c"])
        XCTAssertEqual(texts([post("b", at: nil), post("a", at: 1)]), ["a", "b"])
        XCTAssertEqual(texts([post("b", at: 2), post("a", at: nil)]), ["a", "b"])
        XCTAssertEqual(texts([post("a", at: 1)]), ["a"])
        XCTAssertEqual(texts([]), [])
    }

    /// The server's order is kept even where its clock went backwards between posts.
    func testOrderIsNotChangedWithinTheList() {
        XCTAssertEqual(texts([post("c", at: 150), post("b", at: 200), post("a", at: 100)]), ["a", "b", "c"])
    }
}
