import XCTest
@testable import WamuCore

final class PersonPaletteTests: XCTestCase {
    func testPaletteNeverGivesBothPeopleTheSameColor() {
        let same = PersonPalette.resolve(mine: "#3730A3", partner: "#3730A3")
        XCTAssertNotEqual(same.mine, same.partner)
        XCTAssertEqual(same.mine.hex, "#3730A3")
        let defaults = PersonPalette.resolve(mine: nil, partner: nil)
        XCTAssertEqual(defaults.mine.name, "Pink")
        XCTAssertEqual(defaults.partner.name, "Indigo")
        XCTAssertEqual(PersonPalette.resolve(mine: "#0f766e", partner: "#C2186B").partner.name, "Pink")
    }
}
}
