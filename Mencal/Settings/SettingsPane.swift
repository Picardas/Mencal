import SwiftUI

/// The Settings tabs' shared width.
enum SettingsPane {
    static let width: CGFloat = 480
}

extension View {
    /// A grouped form that fits its content, for the shorter tabs.
    func settingsPane() -> some View {
        formStyle(.grouped)
            .scrollDisabled(true)
            .frame(width: SettingsPane.width)
            .fixedSize(horizontal: false, vertical: true)
    }
}
