import XCTest
@testable import WamuCore

final class MerchantNormalizerTests: XCTestCase {
    func testCleansNoisyDescriptors() {
        XCTAssertEqual(MerchantNormalizer.displayName("UBER 072515 SF**POOL**"), "Uber")
        XCTAssertEqual(MerchantNormalizer.displayName("NETFLIX.COM 866-579-7172"), "Netflix")
        XCTAssertEqual(MerchantNormalizer.displayName("POS DEBIT AMZN Mktp US*2K3"), "Amazon")
    }

    func testUnknownMerchantIsTitleCased() {
        XCTAssertEqual(MerchantNormalizer.displayName("BLUE BOTTLE COFFEE 123"), "Blue Bottle Coffee")
    }

    func testKeysGroupVariants() {
        XCTAssertEqual(MerchantNormalizer.key("Spotify USA"), MerchantNormalizer.key("SPOTIFY P1234"))
    }
}
