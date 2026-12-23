import XCTest
@testable import RecastCore

final class HelpGuideTests: XCTestCase {
    func testTitlesAreUniqueAndNothingIsEmpty() {
        XCTAssertEqual(Set(HelpGuide.sections.map(\.id)).count, HelpGuide.sections.count)
        for section in HelpGuide.sections {
            XCTAssertFalse(section.topics.isEmpty, section.title)
            XCTAssertEqual(Set(section.topics.map(\.id)).count, section.topics.count, section.title)
            XCTAssertTrue(section.topics.allSatisfy { !$0.text.isEmpty }, section.title)
        }
    }

    func testSearchFindsTopicsByEveryWord() {
        XCTAssertEqual(HelpGuide.matching("  "), HelpGuide.sections)
        XCTAssertEqual(HelpGuide.matching("ZERO crossing").flatMap(\.topics).map(\.title), ["Align for layering"])
        // Words may come from the section's title and the text together.
        XCTAssertEqual(HelpGuide.matching("volume clipped").flatMap(\.topics).map(\.title), ["Change by"])
        XCTAssertTrue(HelpGuide.matching("zero zebra").isEmpty)
    }

    /// Every volume mode has its explanation under the name the menu shows.
    func testVolumeModesAreExplained() {
        let titles = Set(HelpGuide.sections.first { $0.title == "Volume" }?.topics.map(\.title) ?? [])
        for mode in VolumeMode.allCases where mode != .none { XCTAssertTrue(titles.contains(mode.title), mode.title) }
    }
}
