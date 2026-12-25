import Foundation
import Testing
@testable import SederNotebook

/// The privacy manifest that ships in the app: it must read as a property list and say what
/// the app does. The app tracks nobody. Connecting to the platform, in a build that can, tells it
/// two things: whose account it is, and what the iPad is called. Nothing the student wrote is
/// among them. Of the APIs that need a stated reason the app calls three: the user defaults, for
/// the student's own choices; the room left on the iPad, to say so before there is none and to keep
/// no earlier versions then; and the dates of files in its own folder, to put the pages of a
/// notebook that no index lists in order.
struct PrivacyManifestTests {
    @Test func theManifestSaysNoTrackingWhatConnectingSendsAndTheThreeReasons() throws {
        let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "App/PrivacyInfo.xcprivacy")
        let manifest = try #require(try PropertyListSerialization.propertyList(from: Data(contentsOf: file), format: nil) as? [String: Any])
        #expect(manifest["NSPrivacyTracking"] as? Bool == false)
        #expect((manifest["NSPrivacyTrackingDomains"] as? [Any])?.isEmpty == true)
        let sent = try #require(manifest["NSPrivacyCollectedDataTypes"] as? [[String: Any]])
        #expect(sent.map { $0["NSPrivacyCollectedDataType"] as? String } == ["NSPrivacyCollectedDataTypeUserID", "NSPrivacyCollectedDataTypeOtherDataTypes"])
        for one in sent {
            #expect(one["NSPrivacyCollectedDataTypeLinked"] as? Bool == true)
            #expect(one["NSPrivacyCollectedDataTypeTracking"] as? Bool == false)
            #expect(one["NSPrivacyCollectedDataTypePurposes"] as? [String] == ["NSPrivacyCollectedDataTypePurposeAppFunctionality"])
        }
        let apis = try #require(manifest["NSPrivacyAccessedAPITypes"] as? [[String: Any]])
        #expect(apis.count == 3)
        #expect(apis.first?["NSPrivacyAccessedAPIType"] as? String == "NSPrivacyAccessedAPICategoryUserDefaults")
        #expect(apis.first?["NSPrivacyAccessedAPITypeReasons"] as? [String] == ["CA92.1"])
        #expect(apis.dropFirst().first?["NSPrivacyAccessedAPIType"] as? String == "NSPrivacyAccessedAPICategoryDiskSpace")
        #expect(apis.dropFirst().first?["NSPrivacyAccessedAPITypeReasons"] as? [String] == ["E174.1", "85F4.1"])
        #expect(apis.last?["NSPrivacyAccessedAPIType"] as? String == "NSPrivacyAccessedAPICategoryFileTimestamp")
        #expect(apis.last?["NSPrivacyAccessedAPITypeReasons"] as? [String] == ["C617.1"])
    }

    #if canImport(UIKit)
    @Test func theScreenSpeaksOfThePlatformOnlyWhereTheAppCanConnectToIt() {
        #expect(!AboutScreen.privacy(connects: false).contains("סדר"))
        #expect(AboutScreen.privacy(connects: false).contains("האפליקציה לא אוספת מידע ולא שולחת אותו לאף אחד."))
        #expect(AboutScreen.privacy(connects: true).contains("שום דבר ממה שכתבת לא נשלח לסדר"))
        #expect(AboutScreen.privacy(connects: true).contains("שם האייפד"))
    }
    #endif
}
