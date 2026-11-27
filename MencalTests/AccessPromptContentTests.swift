import Foundation
import Testing
@testable import Mencal

@Suite struct AccessPromptContentTests {
    @Test func grantedAccessShowsNoPrompt() {
        #expect(AccessPromptContent(.granted) == nil)
    }

    @Test(arguments: [
        (CalendarStore.Access.notDetermined, AccessPromptContent.Action?.some(.requestAccess)),
        (.denied, .openPrivacySettings),
        (.writeOnly, .openPrivacySettings),
        (.restricted, nil),
    ])
    func eachAccessHasItsMessageAndButton(access: CalendarStore.Access, action: AccessPromptContent.Action?) throws {
        let content = try #require(AccessPromptContent(access))
        #expect(content.action == action)
        #expect(!String(localized: content.message).isEmpty)
    }

    @Test func restrictedAccessSaysWhoManagesIt() throws {
        let content = try #require(AccessPromptContent(.restricted))
        #expect(String(localized: content.message).contains("administrator"))
    }
}
