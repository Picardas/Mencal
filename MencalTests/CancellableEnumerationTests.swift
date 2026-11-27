import Testing
@testable import Mencal

/// EventReader's read loop without EventKit (CancellableEnumeration): every value, or nil once the
/// task is canceled, stopping the enumeration there.
@Suite struct CancellableEnumerationTests {
    /// Enumerates 1…5 as EventKit's callback does, stopping when told to; records what it offered.
    private final class Source {
        var offered: [Int] = []
        func enumerate(_ each: (Int) -> Bool) {
            for item in 1...5 {
                offered.append(item)
                if !each(item) { return }
            }
        }
    }

    @Test func aReadThatRunsToTheEndGivesEveryValueKept() async {
        let source = Source()
        let values = await Task {
            CancellableEnumeration.collect(source.enumerate) { $0.isMultiple(of: 2) ? nil : $0 * 10 }
        }.value
        #expect(values == [10, 30, 50])
        #expect(source.offered == [1, 2, 3, 4, 5])
    }

    @Test func aCanceledReadReturnsNothing() async {
        let source = Source()
        let values = await Task {
            CancellableEnumeration.collect(source.enumerate) { item -> Int? in
                // The menu closes, or navigation moves on, while the second item is copied.
                if item == 2 { withUnsafeCurrentTask { $0?.cancel() } }
                return item
            }
        }.value
        #expect(values == nil)
        // Stopped at the next item, not run to the end.
        #expect(source.offered == [1, 2, 3])
    }
}
