import os

extension Logger {
    /// Mencal's logger for one type. The subsystem is the release bundle ID in every build, so
    /// one `log stream --predicate 'subsystem == "com.picardas.Mencal"'` sees all of them.
    nonisolated init(category: String) {
        self.init(subsystem: "com.picardas.Mencal", category: category)
    }
}
