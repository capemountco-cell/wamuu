import XCTest
@testable import WamuCore

final class MerchantNormalizerTests: XCTestCase {
    func testCleansNoisyDescriptors() {
        XCTAssertEqual(MerchantNormalizer.displayName("UBER 072515 SF**POOL**"), "Uber")
        XCTAssertEqual(MerchantNormalizer.displayName("NETFLIX.COM 866-579-7172"), "Netflix")
        XCTAssertEqual(MerchantNormalizer.displayName("POS DEBIT AMZN Mktp US*2K3"), "Amazon")
    }

    func testCashAppNamesThePerson() {
        XCTAssertEqual(MerchantNormalizer.displayName("PMNT RCVD 12/15 CASH APP*NICHOLAS SHER"), "Cash App · Nicholas Sher")
        XCTAssertEqual(MerchantNormalizer.displayName("CASH APP*NICHO 07/20 #XXXXX1029 PMNT RCVD CASH APP*NICHOLAS"), "Cash App · Nicholas")
        XCTAssertEqual(MerchantNormalizer.displayName("PMNT SENT 0609 CASH APP*NICHOLAS SHERI Oakland CA XXXXX6616"), "Cash App · Nicholas Sheri")
    }

    func testUnknownMerchantIsTitleCased() {
        XCTAssertEqual(MerchantNormalizer.displayName("BLUE BOTTLE COFFEE 123"), "Blue Bottle Coffee")
    }

    func testKeysGroupVariants() {
        XCTAssertEqual(MerchantNormalizer.key("Spotify USA"), MerchantNormalizer.key("SPOTIFY P1234"))
    }
}
