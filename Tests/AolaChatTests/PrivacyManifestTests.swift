import XCTest
@testable import AolaChat

/// The privacy manifest the package ships: no tracking, no required-reason APIs,
/// and what the visitor types declared as user content for app functionality.
final class PrivacyManifestTests: XCTestCase {
    func testManifestDeclaresUserContentOnly() throws {
        let url = try XCTUnwrap(Bundle.module.url(forResource: "PrivacyInfo", withExtension: "xcprivacy"))
        let plist = try PropertyListSerialization.propertyList(from: Data(contentsOf: url), format: nil)
        let manifest = try XCTUnwrap(plist as? [String: Any])
        XCTAssertEqual(manifest["NSPrivacyTracking"] as? Bool, false)
        XCTAssertEqual((manifest["NSPrivacyTrackingDomains"] as? [Any])?.count, 0)
        XCTAssertEqual((manifest["NSPrivacyAccessedAPITypes"] as? [Any])?.count, 0)
        let types = try XCTUnwrap(manifest["NSPrivacyCollectedDataTypes"] as? [[String: Any]])
        XCTAssertEqual(types.count, 1)
        let type = try XCTUnwrap(types.first)
        XCTAssertEqual(Set(type.keys), ["NSPrivacyCollectedDataType", "NSPrivacyCollectedDataTypeLinked",
                                        "NSPrivacyCollectedDataTypeTracking", "NSPrivacyCollectedDataTypePurposes"])
        XCTAssertEqual(type["NSPrivacyCollectedDataType"] as? String, "NSPrivacyCollectedDataTypeOtherUserContent")
        XCTAssertEqual(type["NSPrivacyCollectedDataTypeLinked"] as? Bool, false)
        XCTAssertEqual(type["NSPrivacyCollectedDataTypeTracking"] as? Bool, false)
        XCTAssertEqual(type["NSPrivacyCollectedDataTypePurposes"] as? [String], ["NSPrivacyCollectedDataTypePurposeAppFunctionality"])
    }
}
