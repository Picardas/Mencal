import AppKit
import Testing
@testable import Mencal

/// Unit tests for `ObjCSignature`, plus live signature checks for the private methods `MenuGrayHighlight` calls.
@Suite struct ObjCSignatureTests {
    // -[NSArray objectAtIndex:] returns an object and takes an NSUInteger ("Q").
    private let objectAtIndex = NSSelectorFromString("objectAtIndex:")

    @Test func aMatchingSignaturePasses() {
        #expect(ObjCSignature.matches(NSArray.self, objectAtIndex, returns: "@", arguments: ["Q"]))
    }

    @Test func aWrongSignedIntegerFails() {
        #expect(!ObjCSignature.matches(NSArray.self, objectAtIndex, returns: "@", arguments: ["q"]))
    }

    @Test func aWrongCountOrReturnFails() {
        #expect(!ObjCSignature.matches(NSArray.self, objectAtIndex, returns: "@", arguments: ["Q", "@"]))
        #expect(!ObjCSignature.matches(NSArray.self, objectAtIndex, returns: "v", arguments: ["Q"]))
    }

    @Test func aMissingMethodFails() {
        #expect(!ObjCSignature.matches(NSArray.self, NSSelectorFromString("noSuchMethod:"), returns: "@", arguments: ["@"]))
    }

    /// The gray highlight's private methods have the signatures traced on 27.2: the menu's impl is an
    /// object, and its options an NSInteger or NSUInteger. Fails loudly when a macOS 27 update changes
    /// them; skipped outside `MenuGrayHighlight.supportedMajors`.
    @Test(.enabled("the gray highlight is only applied on the macOS versions it was traced on") {
        let major = ProcessInfo.processInfo.operatingSystemVersion.majorVersion
        return await MainActor.run { MenuGrayHighlight.supportedMajors.contains(major) }
    })
    func theGrayHighlightsPrivateMethodsHaveTheTracedSignatures() throws {
        #expect(ObjCSignature.matches(NSMenu.self, NSSelectorFromString("_cocoaImplIfExists"), returns: "@", arguments: []))
        let impl: AnyClass = try #require(NSClassFromString(MenuGrayHighlight.implClassName))
        let getter = NSSelectorFromString("presentationOptions")
        let setter = NSSelectorFromString("setPresentationOptions:")
        #expect(["q", "Q"].contains { ObjCSignature.matches(impl, getter, returns: $0, arguments: []) })
        #expect(["q", "Q"].contains { ObjCSignature.matches(impl, setter, returns: "v", arguments: [$0]) })
    }

    /// Corner alignment's private methods have the signatures traced on macOS 27: the menu's impl
    /// exposes `presentationContext` (`NSMenuContext`), whose `positioningRect` getter/setter use `CGRect`.
    @Test(.enabled("corner alignment is only applied on the macOS versions it was traced on") {
        let major = ProcessInfo.processInfo.operatingSystemVersion.majorVersion
        return await MainActor.run { MenuCornerAlignment.supportedMajors.contains(major) }
    })
    func theCornerAlignmentsPrivateMethodsHaveTheTracedSignatures() throws {
        #expect(ObjCSignature.matches(NSMenu.self, NSSelectorFromString("_cocoaImplIfExists"), returns: "@", arguments: []))
        let impl: AnyClass = try #require(NSClassFromString(MenuCornerAlignment.implClassName))
        #expect(ObjCSignature.matches(impl, NSSelectorFromString("presentationContext"), returns: "@", arguments: []))
        let context: AnyClass = try #require(NSClassFromString(MenuCornerAlignment.contextClassName))
        #expect(ObjCSignature.matches(
            context,
            NSSelectorFromString("positioningRect"),
            returns: MenuCornerAlignment.rectEncoding,
            arguments: []
        ))
        #expect(ObjCSignature.matches(
            context,
            NSSelectorFromString("setPositioningRect:"),
            returns: "v",
            arguments: [MenuCornerAlignment.rectEncoding]
        ))
    }

    @Test func structArgumentsAndTypeQualifiersMatchCorrectly() {
        #expect(ObjCSignature.matches(
            NSView.self,
            NSSelectorFromString("frame"),
            returns: MenuCornerAlignment.rectEncoding,
            arguments: []
        ))
        #expect(ObjCSignature.matches(
            NSView.self,
            NSSelectorFromString("setFrame:"),
            returns: "v",
            arguments: [MenuCornerAlignment.rectEncoding]
        ))
        #expect(!ObjCSignature.matches(
            NSView.self,
            NSSelectorFromString("setFrame:"),
            returns: "v",
            arguments: ["{CGPoint=dd}"]
        ))
        // `const` qualifier (`r`) in `const void *` (`r^v`) and `const char *` (`r*`) is stripped.
        #expect(ObjCSignature.matches(NSData.self, NSSelectorFromString("bytes"), returns: "^v", arguments: []))
        #expect(ObjCSignature.matches(
            NSData.self,
            NSSelectorFromString("initWithBytes:length:"),
            returns: "@",
            arguments: ["^v", "Q"]
        ))
        #expect(ObjCSignature.matches(NSString.self, NSSelectorFromString("UTF8String"), returns: "*", arguments: []))
    }
}
