/// Collects values from a callback enumeration, as EventKit's `enumerateEvents` gives its events,
/// stopping as soon as the task is canceled. A canceled read gives nil, never a partial list, so
/// nothing can keep or show half a month. Kept free of EventKit so the stop is tested.
nonisolated enum CancellableEnumeration {
    /// `enumerate` calls its argument once per item, and stops when that returns false.
    /// `transform` gives nil for an item to leave out.
    static func collect<Item, Value>(
        _ enumerate: (_ each: (Item) -> Bool) -> Void, transform: (Item) -> Value?
    ) -> [Value]? {
        var values: [Value] = []
        var isCancelled = false
        // Neither closure escapes: `enumerate` calls its argument only before it returns.
        withoutActuallyEscaping(transform) { transform in
            enumerate { item in
                if Task.isCancelled {
                    isCancelled = true
                    return false
                }
                if let value = transform(item) { values.append(value) }
                return true
            }
        }
        return isCancelled ? nil : values
    }
}
