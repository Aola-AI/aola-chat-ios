import XCTest
@testable import AolaChat

/// The privacy manifest the package ships: no tracking, one required-reason API
/// (system boot time, for the action gate's monotonic clock), and what the visitor
/// may type (name, email, phone, other content) and the user id (the `sub` of the app's
/// `userToken`) declared as linked, for app functionality.
final class PrivacyManifestTests: XCTestCase {
    func testManifestDeclaresWhatTheVisitorMayType() throws {
        let url = try XCTUnwrap(Bundle.module.url(forResource: "PrivacyInfo", withExtension: "xcprivacy"))
        let plist = try PropertyListSerialization.propertyList(from: Data(contentsOf: url), format: nil)
        let manifest = try XCTUnwrap(plist as? [String: Any])
        XCTAssertEqual(manifest["NSPrivacyTracking"] as? Bool, false)
        XCTAssertEqual((manifest["NSPrivacyTrackingDomains"] as? [Any])?.count, 0)
        // `ProcessInfo.systemUptime` times the gap between two page actions on the
        // device (reason 35F9.1); nothing else from the list is used.
        let apis = try XCTUnwrap(manifest["NSPrivacyAccessedAPITypes"] as? [[String: Any]])
        XCTAssertEqual(apis.count, 1)
        XCTAssertEqual(Set(apis.first?.keys.map { $0 } ?? []), ["NSPrivacyAccessedAPIType", "NSPrivacyAccessedAPITypeReasons"])
        XCTAssertEqual(apis.first?["NSPrivacyAccessedAPIType"] as? String, "NSPrivacyAccessedAPICategorySystemBootTime")
        XCTAssertEqual(apis.first?["NSPrivacyAccessedAPITypeReasons"] as? [String], ["35F9.1"])
        let types = try XCTUnwrap(manifest["NSPrivacyCollectedDataTypes"] as? [[String: Any]])
        XCTAssertEqual(types.map { $0["NSPrivacyCollectedDataType"] as? String },
                       ["NSPrivacyCollectedDataTypeName", "NSPrivacyCollectedDataTypeEmailAddress",
                        "NSPrivacyCollectedDataTypePhoneNumber", "NSPrivacyCollectedDataTypeUserID",
                        "NSPrivacyCollectedDataTypeOtherUserContent"])
        for type in types {
            XCTAssertEqual(Set(type.keys), ["NSPrivacyCollectedDataType", "NSPrivacyCollectedDataTypeLinked",
                                            "NSPrivacyCollectedDataTypeTracking", "NSPrivacyCollectedDataTypePurposes"])
            XCTAssertEqual(type["NSPrivacyCollectedDataTypeLinked"] as? Bool, true)
            XCTAssertEqual(type["NSPrivacyCollectedDataTypeTracking"] as? Bool, false)
            XCTAssertEqual(type["NSPrivacyCollectedDataTypePurposes"] as? [String], ["NSPrivacyCollectedDataTypePurposeAppFunctionality"])
        }
    }
}
