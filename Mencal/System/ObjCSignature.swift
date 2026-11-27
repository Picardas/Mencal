import Foundation
import ObjectiveC

/// Checks an Objective-C method's type signature before a private method is
/// called, so a changed signature means a fallback, not a crash.
nonisolated enum ObjCSignature {
    /// Whether `selector` on `cls` returns and takes exactly these type encodings
    /// (after self and _cmd), e.g. "@" for an object, "q" for NSInteger, "Q" for
    /// NSUInteger. Type qualifiers such as `r` (const) are ignored.
    static func matches(_ cls: AnyClass, _ selector: Selector, returns: String, arguments: [String]) -> Bool {
        guard let method = class_getInstanceMethod(cls, selector),
              method_getNumberOfArguments(method) == UInt32(arguments.count + 2)
        else { return false }
        guard type(method_copyReturnType(method)) == returns else { return false }
        for (index, expected) in arguments.enumerated() {
            guard let argument = method_copyArgumentType(method, UInt32(index + 2)), type(argument) == expected
            else { return false }
        }
        return true
    }

    private static func type(_ pointer: UnsafeMutablePointer<CChar>) -> String {
        defer { free(pointer) }
        return String(cString: pointer).trimmingCharacters(in: CharacterSet(charactersIn: "rnNoORV"))
    }
}
