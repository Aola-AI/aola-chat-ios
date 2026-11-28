import XCTest
@testable import AolaChat

/// The privacy manifest the package ships: no tracking, no required-reason APIs,
/// and what the visitor may type (name, email, phone, other content) declared as linked, for app functionality.
final class PrivacyManifestTests: XCTestCase {
    func testManifestDeclaresWhatTheVisitorMayType() throws {
        let url = try XCTUnwrap(Bundle.module.url(forResource: "PrivacyInfo", withExtension: "xcprivacy"))
        let plist = try PropertyListSerialization.propertyList(from: Data(contentsOf: url), format: nil)
        let manifest = try XCTUnwrap(plist as? [String: Any])
        XCTAssertEqual(manifest["NSPrivacyTracking"] as? Bool, false)
        XCTAssertEqual((manifest["NSPrivacyTrackingDomains"] as? [Any])?.count, 0)
        XCTAssertEqual((manifest["NSPrivacyAccessedAPITypes"] as? [Any])?.count, 0)
        let types = try XCTUnwrap(manifest["NSPrivacyCollectedDataTypes"] as? [[String: Any]])
        XCTAssertEqual(types.map { $0["NSPrivacyCollectedDataType"] as? String },
                       ["NSPrivacyCollectedDataTypeName", "NSPrivacyCollectedDataTypeEmailAddress",
                        "NSPrivacyCollectedDataTypePhoneNumber", "NSPrivacyCollectedDataTypeOtherUserContent"])
        for type in types {
            XCTAssertEqual(Set(type.keys), ["NSPrivacyCollectedDataType", "NSPrivacyCollectedDataTypeLinked",
                                            "NSPrivacyCollectedDataTypeTracking", "NSPrivacyCollectedDataTypePurposes"])
            XCTAssertEqual(type["NSPrivacyCollectedDataTypeLinked"] as? Bool, true)
            XCTAssertEqual(type["NSPrivacyCollectedDataTypeTracking"] as? Bool, false)
            XCTAssertEqual(type["NSPrivacyCollectedDataTypePurposes"] as? [String], ["NSPrivacyCollectedDataTypePurposeAppFunctionality"])
        }
    }
}
