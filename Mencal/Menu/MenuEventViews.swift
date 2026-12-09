import AppKit
import CoreGraphics
import Foundation

/// Base view for interactive `NSMenuItem.view` rows, drawing a continuous gray pill highlight on
/// hover and press that matches Apple's Wi-Fi menu disclosure and `MenuGrayHighlight`.
class MenuPillHighlightView: NSView {
    private var hoverTrackingArea: NSTrackingArea?
    private(set) var isHovered = false
    private(set) var isPressed = false
    private(set) var isMenuHighlighted = false

    var showsHighlight: Bool {
        isHovered || isPressed || isMenuHighlighted || (enclosingMenuItem?.isHighlighted == true)
    }

    var pillCornerRadius: CGFloat { 8 }

    override var allowsVibrancy: Bool { true }
    override var isFlipped: Bool { true }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        autoresizingMask = [.width]
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let hoverTrackingArea {
            removeTrackingArea(hoverTrackingArea)
        }
        // Menu bar tracking runs outside an active app, so `.activeAlways` is required.
        let area = NSTrackingArea(
            rect: .zero,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self
        )
        addTrackingArea(area)
        hoverTrackingArea = area
    }

    override func mouseEntered(with event: NSEvent) {
        isHovered = true
        needsDisplay = true
    }

    override func mouseExited(with event: NSEvent) {
        isHovered = false
        needsDisplay = true
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil {
            resetHighlightState()
        }
    }

    override func viewDidHide() {
        super.viewDidHide()
        resetHighlightState()
    }

    func setPressed(_ pressed: Bool) {
        guard isPressed != pressed else { return }
        isPressed = pressed
        needsDisplay = true
    }

    func setMenuHighlighted(_ highlighted: Bool) {
        guard isMenuHighlighted != highlighted else { return }
        isMenuHighlighted = highlighted
        needsDisplay = true
    }

    func clearHover() {
        guard isHovered else { return }
        isHovered = false
        needsDisplay = true
    }

    private func resetHighlightState() {
        guard isHovered || isPressed || isMenuHighlighted else { return }
        isHovered = false
        isPressed = false
        isMenuHighlighted = false
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        guard showsHighlight else { return }
        let pillRect = bounds.insetBy(dx: 5, dy: 1)
        guard !pillRect.isEmpty else { return }
        let path = NSBezierPath(
            roundedRect: pillRect,
            xRadius: pillCornerRadius,
            yRadius: pillCornerRadius
        )
        NSColor.quaternaryLabelColor.setFill()
        path.fill()
    }
}

private extension NSView {
    func pinPreferredSize(_ size: NSSize) {
        let widthConstraint = widthAnchor.constraint(equalToConstant: size.width)
        widthConstraint.priority = NSLayoutConstraint.Priority(999)
        let heightConstraint = heightAnchor.constraint(equalToConstant: size.height)
        heightConstraint.priority = NSLayoutConstraint.Priority(999)
        NSLayoutConstraint.activate([widthConstraint, heightConstraint])
    }

    func propagateLayoutDirectionToSubviews(_ direction: NSUserInterfaceLayoutDirection) {
        for subview in subviews {
            subview.userInterfaceLayoutDirection = direction
            subview.propagateLayoutDirectionToSubviews(direction)
            subview.needsLayout = true
        }
        needsLayout = true
    }
}

/// Primary two-tone section header for the selected day (`Today` in label ink, date in secondary
/// ink), anchoring the top of the agenda above both empty states and collapsed upcoming sections.
final class MenuDayHeaderView: NSView {
    private static let rowHeight: CGFloat = 24
    private static let horizontalInset: CGFloat = 14

    private let fullTitle: String
    private let preferredSize: NSSize
    private let label: NSTextField

    override var intrinsicContentSize: NSSize { preferredSize }

    override var allowsVibrancy: Bool { true }
    override var isFlipped: Bool { true }

    init(full: String, emphasizedRange: Range<String.Index>?, width: CGFloat) {
        self.fullTitle = full

        let attributed = NSMutableAttributedString(
            string: full,
            attributes: [
                .font: NSFont.systemFont(ofSize: 12, weight: .regular),
                .foregroundColor: NSColor.secondaryLabelColor,
            ]
        )
        if let emphasizedRange {
            let nsRange = NSRange(emphasizedRange, in: full)
            attributed.addAttributes(
                [
                    .font: NSFont.systemFont(ofSize: 12.5, weight: .semibold),
                    .foregroundColor: NSColor.labelColor,
                ],
                range: nsRange
            )
            if emphasizedRange.upperBound < full.endIndex,
               full[emphasizedRange.upperBound] == " " {
                let spaceRange = NSRange(
                    emphasizedRange.upperBound..<full.index(after: emphasizedRange.upperBound),
                    in: full
                )
                attributed.addAttribute(.kern, value: 2.5, range: spaceRange)
            }
        }

        label = NSTextField(labelWithAttributedString: attributed)
        label.lineBreakMode = .byTruncatingTail
        label.maximumNumberOfLines = 1
        label.cell?.truncatesLastVisibleLine = true
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        label.translatesAutoresizingMaskIntoConstraints = false

        let preferredSize = NSSize(width: width, height: Self.rowHeight)
        self.preferredSize = preferredSize
        super.init(frame: NSRect(origin: .zero, size: preferredSize))
        autoresizingMask = [.width]

        addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Self.horizontalInset),
            label.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -Self.horizontalInset),
            label.topAnchor.constraint(equalTo: topAnchor, constant: 4),
            label.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -2),
        ])
        pinPreferredSize(preferredSize)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .staticText }
    override func accessibilityLabel() -> String? { fullTitle }
}

/// Interactive agenda row hosted in an `NSMenuItem` that opens its event on Return/Enter or click.
@MainActor
protocol MenuEventRowView: AnyObject {
    func openEvent()
}

/// Subtle inset hairline rule separating distinct upcoming day groups inside `Upcoming`.
final class UpcomingDayDividerView: NSView {
    static let rowHeight: CGFloat = 5
    private static let leadingInset: CGFloat = 25
    private static let trailingInset: CGFloat = 14

    static var dividerRuleColor: NSColor { HairlineRuleView.ruleColor }

    nonisolated static func dividerRuleColor(for appearanceName: NSAppearance.Name) -> NSColor {
        HairlineRuleView.ruleSpec.color(for: appearanceName)
    }

    private let preferredSize: NSSize
    private let ruleView = HairlineRuleView()

    override var intrinsicContentSize: NSSize { preferredSize }
    override var allowsVibrancy: Bool { true }
    override var isFlipped: Bool { true }
    override var userInterfaceLayoutDirection: NSUserInterfaceLayoutDirection {
        didSet { propagateLayoutDirectionToSubviews(userInterfaceLayoutDirection) }
    }

    init(width: CGFloat) {
        let preferredSize = NSSize(width: width, height: Self.rowHeight)
        self.preferredSize = preferredSize
        super.init(frame: NSRect(origin: .zero, size: preferredSize))
        autoresizingMask = [.width]

        ruleView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(ruleView)
        NSLayoutConstraint.activate([
            ruleView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Self.leadingInset),
            ruleView.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -Self.trailingInset),
            ruleView.centerYAnchor.constraint(equalTo: centerYAnchor),
            ruleView.heightAnchor.constraint(equalToConstant: 1),
        ])
        pinPreferredSize(preferredSize)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override func isAccessibilityElement() -> Bool { false }
}

private final class HairlineRuleView: NSView {
    nonisolated static let ruleSpec = MonochromeSpec(
        lightAlpha: 0.065,
        darkAlpha: 0.075,
        highContrastLightAlpha: 0.20,
        highContrastDarkAlpha: 0.20
    )
    nonisolated static let ruleColor = ruleSpec.dynamicColor

    override var allowsVibrancy: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        guard !bounds.isEmpty else { return }
        Self.ruleColor.setFill()
        bounds.fill()
    }
}

/// Inline disclosure row modeled on macOS Wi-Fi's "Other Networks" row: clicking toggles items
/// directly underneath without closing the open `NSMenu`.
final class MenuDisclosureItemView: MenuPillHighlightView {
    enum Style {
        /// Primary section disclosure (`"Upcoming · 5 this week"`).
        case section
        /// Quiet inline disclosure tucked under Today (`"N earlier events"`).
        case subordinate

        var rowHeight: CGFloat {
            switch self {
            case .section: 26
            case .subordinate: 24
            }
        }

        var leadingInset: CGFloat {
            switch self {
            case .section: 14
            case .subordinate: 14
            }
        }

        var titleFont: NSFont {
            switch self {
            case .section: .systemFont(ofSize: 12, weight: .medium)
            case .subordinate: .systemFont(ofSize: 11.5, weight: .regular)
            }
        }

        var titleColor: NSColor {
            switch self {
            case .section: .secondaryLabelColor
            case .subordinate: .tertiaryLabelColor
            }
        }

        var chevronSize: CGFloat {
            switch self {
            case .section: 14
            case .subordinate: 12
            }
        }

        var chevronPointSize: CGFloat {
            switch self {
            case .section: 10
            case .subordinate: 9.5
            }
        }
    }

    private let baseTitle: String
    private let detailWhenCollapsed: String?
    private let detailWhenExpanded: String?
    private let style: Style
    private let titleField: NSTextField
    private let chevronView: NSImageView
    private let preferredSize: NSSize

    private(set) var isExpanded: Bool
    var onToggle: ((Bool) -> Void)?

    var displayedTitleString: String { titleField.attributedStringValue.string }
    var chevronImage: NSImage? { chevronView.image }

    override var intrinsicContentSize: NSSize { preferredSize }

    init(
        title: String,
        detailWhenCollapsed: String? = nil,
        detailWhenExpanded: String? = nil,
        initiallyExpanded: Bool = false,
        style: Style = .section,
        width: CGFloat,
        onToggle: @escaping (Bool) -> Void
    ) {
        self.baseTitle = title
        self.detailWhenCollapsed = detailWhenCollapsed
        self.detailWhenExpanded = detailWhenExpanded
        self.style = style
        self.isExpanded = initiallyExpanded
        self.onToggle = onToggle

        titleField = NSTextField(labelWithString: "")
        titleField.lineBreakMode = .byTruncatingTail
        titleField.maximumNumberOfLines = 1
        titleField.cell?.truncatesLastVisibleLine = true
        titleField.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        titleField.translatesAutoresizingMaskIntoConstraints = false

        chevronView = NSImageView()
        chevronView.image = Self.chevronImage(expanded: initiallyExpanded, style: style)
        chevronView.contentTintColor = .tertiaryLabelColor
        chevronView.imageScaling = .scaleProportionallyDown
        chevronView.translatesAutoresizingMaskIntoConstraints = false

        let preferredSize = NSSize(width: width, height: style.rowHeight)
        self.preferredSize = preferredSize
        super.init(frame: NSRect(origin: .zero, size: preferredSize))

        updateTitleDisplay()
        addSubview(titleField)
        addSubview(chevronView)

        NSLayoutConstraint.activate([
            titleField.leadingAnchor.constraint(equalTo: leadingAnchor, constant: style.leadingInset),
            titleField.centerYAnchor.constraint(equalTo: centerYAnchor),

            chevronView.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -14),
            chevronView.centerYAnchor.constraint(equalTo: centerYAnchor),
            chevronView.leadingAnchor.constraint(greaterThanOrEqualTo: titleField.trailingAnchor, constant: 6),
            chevronView.widthAnchor.constraint(equalToConstant: style.chevronSize),
            chevronView.heightAnchor.constraint(equalToConstant: style.chevronSize),
        ])
        pinPreferredSize(preferredSize)
    }

    override func mouseDown(with event: NSEvent) {
        setPressed(true)
    }

    override func mouseDragged(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        setPressed(bounds.contains(point))
    }

    override func mouseUp(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        let inside = bounds.contains(point)
        setPressed(false)
        if inside {
            toggle()
        }
    }

    func toggle() {
        isExpanded.toggle()
        updateTitleDisplay()
        chevronView.image = Self.chevronImage(expanded: isExpanded, style: style)
        NSAccessibility.post(element: self, notification: .valueChanged)
        onToggle?(isExpanded)
    }

    private var currentDetail: String? {
        isExpanded ? detailWhenExpanded : detailWhenCollapsed
    }

    private func updateTitleDisplay() {
        let full = NSMutableAttributedString(
            string: baseTitle,
            attributes: [
                .font: style.titleFont,
                .foregroundColor: style.titleColor,
            ]
        )
        if let detail = currentDetail {
            full.append(NSAttributedString(
                string: detail,
                attributes: [
                    .font: NSFont.monospacedDigitSystemFont(ofSize: 11.5, weight: .regular),
                    .foregroundColor: NSColor.tertiaryLabelColor,
                ]
            ))
        }
        titleField.attributedStringValue = full
    }

    private static func chevronImage(expanded: Bool, style: Style) -> NSImage? {
        let name = expanded ? "chevron.down" : "chevron.forward"
        let config = NSImage.SymbolConfiguration(pointSize: style.chevronPointSize, weight: .medium)
        return NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(config)
    }

    // MARK: - Accessibility

    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .button }
    override func accessibilityLabel() -> String? { baseTitle + (currentDetail ?? "") }
    override func isAccessibilityExpanded() -> Bool { isExpanded }

    override func accessibilityValue() -> Any? {
        isExpanded ? String(localized: "Expanded") : String(localized: "Collapsed")
    }

    override func accessibilityPerformPress() -> Bool {
        toggle()
        return true
    }
}

/// Interactive event row hosted inside an `NSMenuItem` for the selected day, supporting the live
/// `"Now"` indicator, `"Tentative"` / `"Pending"` badges, subtitle lines, and `"Join"` button.
final class EventMenuItemView: MenuPillHighlightView, MenuEventRowView {
    private static let horizontalInset: CGFloat = 14
    private static let verticalInset: CGFloat = 6
    private static let barWidth: CGFloat = 3
    private static let singleLineHeight: CGFloat = 40
    private static let twoLineHeight: CGFloat = 54

    override var pillCornerRadius: CGFloat { 10 }

    let event: CalendarEvent
    let isInProgress: Bool
    let isPast: Bool
    let namesCalendar: Bool
    private(set) var displayTitle: String
    private(set) var subtitleLines: [String]
    private(set) var joinButton: NSButton?
    private(set) var isShowingNowBadge: Bool
    private(set) var statusBadgeTitle: String?

    private let preferredSize: NSSize
    private let barView: MenuColorBarView
    private let titleRow: NSStackView
    var onOpenEvent: ((CalendarEvent) -> Void)?
    var onJoinMeeting: ((URL) -> Void)?

    var renderedBadgeTitles: [String] {
        titleRow.arrangedSubviews.compactMap { ($0 as? MenuCapsuleBadgeView)?.title }
    }
    var colorBarFrame: CGRect { barView.frame }
    var colorBarColor: NSColor? { barView.color }

    override var intrinsicContentSize: NSSize { preferredSize }

    init(
        event: CalendarEvent,
        displayTitle: String,
        subtitleLines: [String],
        isInProgress: Bool,
        isPast: Bool = false,
        namesCalendar: Bool = false,
        width: CGFloat,
        onOpenEvent: @escaping (CalendarEvent) -> Void,
        onJoinMeeting: @escaping (URL) -> Void
    ) {
        self.event = event
        self.displayTitle = displayTitle
        self.subtitleLines = subtitleLines
        self.isInProgress = isInProgress
        self.isPast = isPast
        self.namesCalendar = namesCalendar
        self.isShowingNowBadge = isInProgress
        self.onOpenEvent = onOpenEvent
        self.onJoinMeeting = onJoinMeeting

        let participationTitle: String? = switch event.participation {
        case .tentative: String(localized: "Tentative")
        case .pending: String(localized: "Pending")
        case .accepted, .unknown: nil
        }
        self.statusBadgeTitle = participationTitle

        let height = subtitleLines.count <= 1 ? Self.singleLineHeight : Self.twoLineHeight
        let preferredSize = NSSize(width: width, height: height)
        self.preferredSize = preferredSize

        let isUnconfirmed = event.participation == .tentative || event.participation == .pending
        let barColor = (NSColor(cgColor: event.color) ?? .controlAccentColor)
            .dynamicWithAlpha((isPast || isUnconfirmed) ? 0.45 : 1.0)
        let barView = MenuColorBarView(color: barColor)
        barView.translatesAutoresizingMaskIntoConstraints = false
        self.barView = barView

        let titleLabel = NSTextField(labelWithString: displayTitle)
        titleLabel.font = .menuFont(ofSize: 0)
        titleLabel.textColor = isPast ? .secondaryLabelColor : .labelColor
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.maximumNumberOfLines = 1
        titleLabel.cell?.truncatesLastVisibleLine = true
        titleLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        let titleRow = NSStackView(views: [titleLabel])
        titleRow.orientation = .horizontal
        titleRow.alignment = .centerY
        titleRow.spacing = 5
        titleRow.translatesAutoresizingMaskIntoConstraints = false

        if isInProgress {
            let nowBadge = MenuCapsuleBadgeView(
                title: String(localized: "Now"),
                textColor: .controlAccentColor,
                fillColor: NSColor.controlAccentColor.dynamicWithAlpha(0.15)
            )
            nowBadge.setContentCompressionResistancePriority(.required, for: .horizontal)
            titleRow.addArrangedSubview(nowBadge)
        } else if let participationTitle {
            let statusBadge = MenuCapsuleBadgeView(
                title: participationTitle,
                textColor: .secondaryLabelColor,
                fillColor: .quaternaryLabelColor
            )
            statusBadge.setContentCompressionResistancePriority(.required, for: .horizontal)
            titleRow.addArrangedSubview(statusBadge)
        }
        self.titleRow = titleRow

        super.init(frame: NSRect(origin: .zero, size: preferredSize))

        addSubview(barView)

        let contentStack = NSStackView(views: [titleRow])
        contentStack.orientation = .vertical
        contentStack.alignment = .leading
        contentStack.spacing = 1.5
        contentStack.translatesAutoresizingMaskIntoConstraints = false

        for line in subtitleLines {
            let subtitleLabel = NSTextField(labelWithString: line)
            subtitleLabel.font = .menuFont(ofSize: NSFont.smallSystemFontSize)
            subtitleLabel.textColor = isPast ? .tertiaryLabelColor : .secondaryLabelColor
            subtitleLabel.lineBreakMode = .byTruncatingTail
            subtitleLabel.maximumNumberOfLines = 1
            subtitleLabel.cell?.truncatesLastVisibleLine = true
            subtitleLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            contentStack.addArrangedSubview(subtitleLabel)
        }

        addSubview(contentStack)

        var constraints = [
            barView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Self.horizontalInset),
            barView.topAnchor.constraint(equalTo: topAnchor, constant: Self.verticalInset),
            barView.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -Self.verticalInset),
            barView.widthAnchor.constraint(equalToConstant: Self.barWidth),

            contentStack.leadingAnchor.constraint(equalTo: barView.trailingAnchor, constant: 8),
            contentStack.centerYAnchor.constraint(equalTo: centerYAnchor),
        ]

        if event.meetingURL != nil {
            let button = NSButton(
                title: String(localized: "Join"),
                target: self,
                action: #selector(joinClicked)
            )
            button.controlSize = .small
            button.bezelStyle = .push
            button.font = .systemFont(ofSize: 11, weight: .semibold)
            button.setContentCompressionResistancePriority(.required, for: .horizontal)
            button.setContentHuggingPriority(.required, for: .horizontal)
            button.setAccessibilityLabel(String(localized: "Join meeting"))
            button.translatesAutoresizingMaskIntoConstraints = false
            addSubview(button)
            self.joinButton = button

            constraints += [
                button.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -Self.horizontalInset),
                button.centerYAnchor.constraint(equalTo: centerYAnchor),
                contentStack.trailingAnchor.constraint(lessThanOrEqualTo: button.leadingAnchor, constant: -8),
            ]
        } else {
            constraints.append(
                contentStack.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -Self.horizontalInset)
            )
        }

        NSLayoutConstraint.activate(constraints)
        pinPreferredSize(preferredSize)
    }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        if let joinButton, !joinButton.isHidden, joinButton.frame.contains(point) {
            return
        }
        setPressed(true)
    }

    override func mouseDragged(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        let insideJoin = joinButton.map { !$0.isHidden && $0.frame.contains(point) } ?? false
        setPressed(bounds.contains(point) && !insideJoin)
    }

    override func mouseUp(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        let insideJoin = joinButton.map { !$0.isHidden && $0.frame.contains(point) } ?? false
        let shouldOpen = bounds.contains(point) && !insideJoin
        setPressed(false)
        if shouldOpen {
            openEvent()
        }
    }

    func openEvent() {
        let targetEvent = event
        let handler = onOpenEvent
        enclosingMenuItem?.menu?.cancelTracking()
        handler?(targetEvent)
    }

    @objc func joinClicked() {
        guard let url = event.meetingURL else { return }
        let handler = onJoinMeeting
        enclosingMenuItem?.menu?.cancelTracking()
        handler?(url)
    }

    // MARK: - Accessibility

    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .button }

    override func accessibilityLabel() -> String? {
        var parts = [displayTitle]
        if isInProgress {
            parts.append(String(localized: "In progress"))
        } else if let statusBadgeTitle {
            parts.append(statusBadgeTitle)
        }
        parts.append(contentsOf: subtitleLines)
        if !namesCalendar, !event.calendarTitle.isEmpty {
            parts.append(event.calendarTitle)
        }
        return parts.joined(separator: ", ")
    }

    override func accessibilityChildren() -> [Any]? {
        []
    }

    override func accessibilityCustomActions() -> [NSAccessibilityCustomAction]? {
        guard event.meetingURL != nil else { return nil }
        return [
            NSAccessibilityCustomAction(name: String(localized: "Join meeting")) { [weak self] in
                self?.joinClicked()
                return true
            },
        ]
    }

    override func accessibilityPerformPress() -> Bool {
        openEvent()
        return true
    }

    override var userInterfaceLayoutDirection: NSUserInterfaceLayoutDirection {
        didSet { propagateLayoutDirectionToSubviews(userInterfaceLayoutDirection) }
    }
}

/// Two-line upcoming event row (`38 pt`, or `52 pt` with a Differentiate Without Color calendar
/// line): 3 pt calendar bar, medium title + optional status badge, trailing localized short weekday
/// pill, and bottom full time range with optional `video.fill` cue and concise venue.
final class UpcomingEventMenuItemView: MenuPillHighlightView, MenuEventRowView {
    private static let horizontalInset: CGFloat = 14
    private static let verticalBarInset: CGFloat = 6
    private static let barWidth: CGFloat = 3
    private static let barToContentGap: CGFloat = 8
    private static let standardHeight: CGFloat = 38
    private static let withCalendarLineHeight: CGFloat = 52

    override var pillCornerRadius: CGFloat { 9 }

    let event: CalendarEvent
    private let dayLabel: String
    let weekdayTagText: String
    let timeText: String
    let venueText: String?
    let statusBadgeTitle: String?

    private let barView: MenuColorBarView
    private let titleLabel: NSTextField
    private let titleStack: NSStackView
    private let weekdayPill: WeekdayPillView
    private let timeLabel: NSTextField
    private let videoIconView: NSImageView?
    private let venueLabel: NSTextField?
    private let calendarLabel: NSTextField?
    private let preferredSize: NSSize
    var onOpenEvent: ((CalendarEvent) -> Void)?

    override var intrinsicContentSize: NSSize { preferredSize }

    var displayedTitle: String { titleLabel.stringValue }
    var hasVideoIcon: Bool { videoIconView != nil }
    var displayedCalendarTitle: String? { calendarLabel?.stringValue }
    var renderedBadgeTitles: [String] {
        titleStack.arrangedSubviews.compactMap { ($0 as? MenuCapsuleBadgeView)?.title }
    }
    var colorBarFrame: CGRect { barView.frame }
    var colorBarColor: NSColor? { barView.color }
    var titleTextColor: NSColor? { titleLabel.textColor }
    var weekdayPillFillColor: NSColor { WeekdayPillView.fillColor }
    var weekdayPillBorderColor: NSColor { WeekdayPillView.borderColor }

    nonisolated static func weekdayPillFillColor(for appearanceName: NSAppearance.Name) -> NSColor {
        WeekdayPillView.fillSpec.color(for: appearanceName)
    }

    nonisolated static func weekdayPillBorderColor(for appearanceName: NSAppearance.Name) -> NSColor {
        WeekdayPillView.borderSpec.color(for: appearanceName)
    }
    var titleLabelFrameInSelf: NSRect { convert(titleLabel.alignmentRect(forFrame: titleLabel.bounds), from: titleLabel) }
    var weekdayPillFrameInSelf: NSRect { convert(weekdayPill.bounds, from: weekdayPill) }
    var timeLabelFrameInSelf: NSRect { convert(timeLabel.alignmentRect(forFrame: timeLabel.bounds), from: timeLabel) }
    var venueLabelFrameInSelf: NSRect? { venueLabel.map { convert($0.alignmentRect(forFrame: $0.bounds), from: $0) } }
    var videoIconFrameInSelf: NSRect? { videoIconView.map { convert($0.bounds, from: $0) } }

    init(
        event: CalendarEvent,
        dayLabel: String,
        weekdayTag: String,
        timeText: String,
        venueText: String? = nil,
        namesCalendar: Bool,
        width: CGFloat,
        onOpenEvent: @escaping (CalendarEvent) -> Void
    ) {
        self.event = event
        self.dayLabel = dayLabel
        self.weekdayTagText = weekdayTag
        self.timeText = timeText
        let resolvedVenue = venueText.flatMap { $0.isEmpty ? nil : $0 }
        self.venueText = resolvedVenue
        self.onOpenEvent = onOpenEvent
        let participationTitle: String? = switch event.participation {
        case .tentative: String(localized: "Tentative")
        case .pending: String(localized: "Pending")
        case .accepted, .unknown: nil
        }
        self.statusBadgeTitle = participationTitle

        let showCalendarLine = namesCalendar && !event.calendarTitle.isEmpty
        let height = showCalendarLine ? Self.withCalendarLineHeight : Self.standardHeight
        let preferredSize = NSSize(width: width, height: height)
        self.preferredSize = preferredSize

        let isUnconfirmed = event.participation == .tentative || event.participation == .pending
        let barColor = (NSColor(cgColor: event.color) ?? .controlAccentColor)
            .dynamicWithAlpha(isUnconfirmed ? 0.45 : 1.0)
        let barView = MenuColorBarView(color: barColor)
        barView.translatesAutoresizingMaskIntoConstraints = false
        self.barView = barView

        let titleLabel = NSTextField(labelWithString: event.title)
        titleLabel.font = .systemFont(ofSize: 12.5, weight: .medium)
        titleLabel.textColor = .labelColor
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.maximumNumberOfLines = 1
        titleLabel.cell?.truncatesLastVisibleLine = true
        titleLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        titleLabel.setContentHuggingPriority(.defaultHigh, for: .horizontal)
        self.titleLabel = titleLabel

        let titleStack = NSStackView(views: [titleLabel])
        titleStack.orientation = .horizontal
        titleStack.alignment = .centerY
        titleStack.spacing = 5
        titleStack.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        titleStack.setContentHuggingPriority(.defaultHigh, for: .horizontal)
        titleStack.translatesAutoresizingMaskIntoConstraints = false
        if let participationTitle {
            let statusBadge = MenuCapsuleBadgeView(
                title: participationTitle,
                textColor: .secondaryLabelColor,
                fillColor: .quaternaryLabelColor
            )
            statusBadge.setContentCompressionResistancePriority(.required, for: .horizontal)
            statusBadge.setContentHuggingPriority(.required, for: .horizontal)
            titleStack.addArrangedSubview(statusBadge)
        }
        self.titleStack = titleStack

        let weekdayPill = WeekdayPillView(title: weekdayTag)
        weekdayPill.translatesAutoresizingMaskIntoConstraints = false
        self.weekdayPill = weekdayPill

        let topRow = NSView()
        topRow.translatesAutoresizingMaskIntoConstraints = false
        topRow.addSubview(titleStack)
        topRow.addSubview(weekdayPill)

        let topRowHeight = topRow.heightAnchor.constraint(equalToConstant: 0)
        topRowHeight.priority = NSLayoutConstraint.Priority(50)

        let timeField = NSTextField(labelWithString: timeText)
        timeField.font = .monospacedDigitSystemFont(ofSize: 11, weight: .regular)
        timeField.textColor = .secondaryLabelColor
        timeField.lineBreakMode = .byTruncatingTail
        timeField.maximumNumberOfLines = 1
        timeField.cell?.truncatesLastVisibleLine = true
        timeField.setContentCompressionResistancePriority(NSLayoutConstraint.Priority(751), for: .horizontal)
        timeField.setContentHuggingPriority(.required, for: .horizontal)
        self.timeLabel = timeField

        let subtitleRow = NSStackView(views: [timeField])
        subtitleRow.orientation = .horizontal
        subtitleRow.alignment = .centerY
        subtitleRow.spacing = 4
        subtitleRow.translatesAutoresizingMaskIntoConstraints = false

        let hasVideo = event.meetingURL != nil
        var createdVideoView: NSImageView?
        var createdVenueLabel: NSTextField?
        if hasVideo || resolvedVenue != nil {
            let dotLabel = NSTextField(labelWithString: "·")
            dotLabel.font = .systemFont(ofSize: 11, weight: .regular)
            dotLabel.textColor = .tertiaryLabelColor
            dotLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
            dotLabel.setContentHuggingPriority(.required, for: .horizontal)
            subtitleRow.addArrangedSubview(dotLabel)

            if hasVideo {
                let iconView = NSImageView()
                let config = NSImage.SymbolConfiguration(pointSize: 9.5, weight: .regular)
                iconView.image = NSImage(systemSymbolName: "video.fill", accessibilityDescription: nil)?
                    .withSymbolConfiguration(config)
                iconView.contentTintColor = .secondaryLabelColor
                iconView.imageScaling = .scaleProportionallyDown
                iconView.setContentCompressionResistancePriority(.required, for: .horizontal)
                iconView.setContentHuggingPriority(.required, for: .horizontal)
                subtitleRow.addArrangedSubview(iconView)
                createdVideoView = iconView
            }

            if let resolvedVenue {
                let venueField = NSTextField(labelWithString: resolvedVenue)
                venueField.font = .systemFont(ofSize: 11, weight: .regular)
                venueField.textColor = .secondaryLabelColor
                venueField.lineBreakMode = .byTruncatingTail
                venueField.maximumNumberOfLines = 1
                venueField.cell?.truncatesLastVisibleLine = true
                venueField.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
                venueField.setContentHuggingPriority(.defaultLow, for: .horizontal)
                subtitleRow.addArrangedSubview(venueField)
                createdVenueLabel = venueField
            }
        }
        self.videoIconView = createdVideoView
        self.venueLabel = createdVenueLabel

        let calLabel: NSTextField?
        if showCalendarLine {
            let field = NSTextField(labelWithString: event.calendarTitle)
            field.font = .systemFont(ofSize: 10.5, weight: .regular)
            field.textColor = .tertiaryLabelColor
            field.lineBreakMode = .byTruncatingTail
            field.maximumNumberOfLines = 1
            field.cell?.truncatesLastVisibleLine = true
            field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            calLabel = field
        } else {
            calLabel = nil
        }
        self.calendarLabel = calLabel

        super.init(frame: NSRect(origin: .zero, size: preferredSize))

        addSubview(barView)

        var contentViews: [NSView] = [topRow, subtitleRow]
        if let calLabel {
            contentViews.append(calLabel)
        }
        let contentStack = NSStackView(views: contentViews)
        contentStack.orientation = .vertical
        contentStack.alignment = .leading
        contentStack.spacing = 1.5
        contentStack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(contentStack)

        var constraints: [NSLayoutConstraint] = [
            barView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Self.horizontalInset),
            barView.topAnchor.constraint(equalTo: topAnchor, constant: Self.verticalBarInset),
            barView.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -Self.verticalBarInset),
            barView.widthAnchor.constraint(equalToConstant: Self.barWidth),

            contentStack.leadingAnchor.constraint(equalTo: barView.trailingAnchor, constant: Self.barToContentGap),
            contentStack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -Self.horizontalInset),
            contentStack.centerYAnchor.constraint(equalTo: centerYAnchor),

            topRow.widthAnchor.constraint(equalTo: contentStack.widthAnchor),
            topRowHeight,
            titleStack.leadingAnchor.constraint(equalTo: topRow.leadingAnchor),
            titleStack.topAnchor.constraint(greaterThanOrEqualTo: topRow.topAnchor),
            titleStack.bottomAnchor.constraint(lessThanOrEqualTo: topRow.bottomAnchor),
            titleStack.centerYAnchor.constraint(equalTo: topRow.centerYAnchor),

            weekdayPill.trailingAnchor.constraint(equalTo: topRow.trailingAnchor),
            weekdayPill.centerYAnchor.constraint(equalTo: titleLabel.centerYAnchor),
            weekdayPill.topAnchor.constraint(greaterThanOrEqualTo: topRow.topAnchor),
            weekdayPill.bottomAnchor.constraint(lessThanOrEqualTo: topRow.bottomAnchor),
            weekdayPill.leadingAnchor.constraint(greaterThanOrEqualTo: titleStack.trailingAnchor, constant: 6),

            subtitleRow.trailingAnchor.constraint(lessThanOrEqualTo: contentStack.trailingAnchor),
        ]
        if let calLabel {
            constraints.append(calLabel.trailingAnchor.constraint(lessThanOrEqualTo: contentStack.trailingAnchor))
        }
        NSLayoutConstraint.activate(constraints)
        pinPreferredSize(preferredSize)
    }

    override func mouseDown(with event: NSEvent) {
        setPressed(true)
    }

    override func mouseDragged(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        setPressed(bounds.contains(point))
    }

    override func mouseUp(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        let shouldOpen = bounds.contains(point)
        setPressed(false)
        if shouldOpen {
            openEvent()
        }
    }

    func openEvent() {
        let targetEvent = event
        let handler = onOpenEvent
        enclosingMenuItem?.menu?.cancelTracking()
        handler?(targetEvent)
    }

    // MARK: - Accessibility

    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .button }
    override func accessibilityChildren() -> [Any]? { [] }

    override func accessibilityLabel() -> String? {
        var parts = [event.title]
        if let statusBadgeTitle {
            parts.append(statusBadgeTitle)
        }
        parts.append(dayLabel)
        parts.append(timeText)
        if let venueText {
            parts.append(venueText)
        }
        if !event.calendarTitle.isEmpty,
           event.calendarTitle.localizedCaseInsensitiveCompare(event.title) != .orderedSame,
           venueText.map({ event.calendarTitle.localizedCaseInsensitiveCompare($0) != .orderedSame }) ?? true {
            parts.append(event.calendarTitle)
        }
        return parts.joined(separator: ", ")
    }

    override func accessibilityPerformPress() -> Bool {
        openEvent()
        return true
    }

    override var userInterfaceLayoutDirection: NSUserInterfaceLayoutDirection {
        didSet { propagateLayoutDirectionToSubviews(userInterfaceLayoutDirection) }
    }
}

private final class WeekdayPillView: NSView {
    nonisolated static let fillSpec = MonochromeSpec(
        lightAlpha: 0.055,
        darkAlpha: 0.08,
        highContrastLightAlpha: 0.085,
        highContrastDarkAlpha: 0.11
    )
    nonisolated static let borderSpec = MonochromeSpec(
        lightAlpha: 0.045,
        darkAlpha: 0.06,
        highContrastLightAlpha: 0.22,
        highContrastDarkAlpha: 0.22
    )
    nonisolated static let fillColor = fillSpec.dynamicColor
    nonisolated static let borderColor = borderSpec.dynamicColor

    private let label: NSTextField

    override var allowsVibrancy: Bool { true }
    override var isFlipped: Bool { true }

    init(title: String) {
        let field = NSTextField(labelWithString: title)
        field.font = .systemFont(ofSize: 10, weight: .medium)
        field.textColor = .secondaryLabelColor
        field.alignment = .center
        field.maximumNumberOfLines = 1
        field.lineBreakMode = .byTruncatingTail
        field.cell?.truncatesLastVisibleLine = true
        field.setContentCompressionResistancePriority(NSLayoutConstraint.Priority(998), for: .horizontal)
        field.setContentCompressionResistancePriority(.required, for: .vertical)
        field.setContentHuggingPriority(.required, for: .horizontal)
        field.setContentHuggingPriority(.required, for: .vertical)
        field.translatesAutoresizingMaskIntoConstraints = false
        self.label = field

        super.init(frame: .zero)
        setContentCompressionResistancePriority(NSLayoutConstraint.Priority(998), for: .horizontal)
        setContentCompressionResistancePriority(.required, for: .vertical)
        setContentHuggingPriority(.required, for: .horizontal)
        setContentHuggingPriority(.required, for: .vertical)

        addSubview(field)
        let preferredMinWidth = widthAnchor.constraint(equalToConstant: 28)
        preferredMinWidth.priority = NSLayoutConstraint.Priority(749)
        NSLayoutConstraint.activate([
            widthAnchor.constraint(greaterThanOrEqualToConstant: 28),
            widthAnchor.constraint(lessThanOrEqualToConstant: 56),
            preferredMinWidth,

            field.topAnchor.constraint(equalTo: topAnchor, constant: 1.5),
            field.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -1.5),
            field.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: 5),
            field.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -5),
            field.centerXAnchor.constraint(equalTo: centerXAnchor),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override func draw(_ dirtyRect: NSRect) {
        guard !bounds.isEmpty else { return }
        let fillPath = NSBezierPath(roundedRect: bounds, xRadius: 4.5, yRadius: 4.5)
        Self.fillColor.setFill()
        fillPath.fill()

        let strokeRect = bounds.insetBy(dx: 0.25, dy: 0.25)
        guard !strokeRect.isEmpty else { return }
        let strokePath = NSBezierPath(roundedRect: strokeRect, xRadius: 4.25, yRadius: 4.25)
        strokePath.lineWidth = 0.5
        Self.borderColor.setStroke()
        strokePath.stroke()
    }
}

private final class MenuColorBarView: NSView {
    let color: NSColor

    init(color: NSColor) {
        self.color = color
        super.init(frame: .zero)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override func draw(_ dirtyRect: NSRect) {
        let path = NSBezierPath(
            roundedRect: bounds,
            xRadius: bounds.width / 2,
            yRadius: bounds.width / 2
        )
        color.setFill()
        path.fill()
    }
}

private final class MenuCapsuleBadgeView: NSView {
    private let fillColor: NSColor
    private let label: NSTextField

    var title: String { label.stringValue }

    init(title: String, textColor: NSColor, fillColor: NSColor) {
        self.fillColor = fillColor
        self.label = NSTextField(labelWithString: title)
        label.font = .systemFont(ofSize: 10, weight: .semibold)
        label.textColor = textColor
        label.translatesAutoresizingMaskIntoConstraints = false
        super.init(frame: .zero)
        addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 6),
            label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
            label.topAnchor.constraint(equalTo: topAnchor, constant: 1.5),
            label.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -1.5),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override func draw(_ dirtyRect: NSRect) {
        let radius = bounds.height / 2
        let path = NSBezierPath(roundedRect: bounds, xRadius: radius, yRadius: radius)
        fillColor.setFill()
        path.fill()
    }
}

private nonisolated struct MonochromeSpec: Sendable {
    let lightAlpha: CGFloat
    let darkAlpha: CGFloat
    let highContrastLightAlpha: CGFloat
    let highContrastDarkAlpha: CGFloat

    var dynamicColor: NSColor {
        NSColor.dynamicMonochrome(
            lightAlpha: lightAlpha,
            darkAlpha: darkAlpha,
            highContrastLightAlpha: highContrastLightAlpha,
            highContrastDarkAlpha: highContrastDarkAlpha
        )
    }

    func color(for appearanceName: NSAppearance.Name) -> NSColor {
        NSColor.monochromeColor(
            for: appearanceName,
            lightAlpha: lightAlpha,
            darkAlpha: darkAlpha,
            highContrastLightAlpha: highContrastLightAlpha,
            highContrastDarkAlpha: highContrastDarkAlpha
        )
    }
}

private nonisolated extension NSColor {
    /// Applies `alpha` lazily per drawing `NSAppearance` so semantic catalog colors stay dynamic
    /// across Light/Dark mode transitions and menu bar appearances.
    func dynamicWithAlpha(_ alpha: CGFloat) -> NSColor {
        NSColor(name: nil) { appearance in
            var resolved = self
            appearance.performAsCurrentDrawingAppearance {
                resolved = self.withAlphaComponent(alpha)
            }
            return resolved
        }
    }
}

nonisolated extension NSColor {
    /// Resolves monochrome light/dark and standard/high-contrast colors for `appearanceName`.
    static func monochromeColor(
        for appearanceName: NSAppearance.Name,
        lightAlpha: CGFloat,
        darkAlpha: CGFloat,
        highContrastLightAlpha: CGFloat,
        highContrastDarkAlpha: CGFloat
    ) -> NSColor {
        switch appearanceName {
        case .accessibilityHighContrastDarkAqua, .accessibilityHighContrastVibrantDark:
            NSColor.white.withAlphaComponent(highContrastDarkAlpha)
        case .accessibilityHighContrastAqua, .accessibilityHighContrastVibrantLight:
            NSColor.black.withAlphaComponent(highContrastLightAlpha)
        case .darkAqua, .vibrantDark:
            NSColor.white.withAlphaComponent(darkAlpha)
        default:
            NSColor.black.withAlphaComponent(lightAlpha)
        }
    }

    /// Dynamic monochrome color resolving light/dark and standard/high-contrast appearances.
    static func dynamicMonochrome(
        lightAlpha: CGFloat,
        darkAlpha: CGFloat,
        highContrastLightAlpha: CGFloat,
        highContrastDarkAlpha: CGFloat
    ) -> NSColor {
        NSColor(name: nil) { appearance in
            let highContrastNames: Set<NSAppearance.Name> = [
                .accessibilityHighContrastAqua,
                .accessibilityHighContrastDarkAqua,
                .accessibilityHighContrastVibrantLight,
                .accessibilityHighContrastVibrantDark,
            ]
            let match = appearance.bestMatch(from: [
                .accessibilityHighContrastAqua,
                .accessibilityHighContrastDarkAqua,
                .accessibilityHighContrastVibrantLight,
                .accessibilityHighContrastVibrantDark,
                .darkAqua,
                .vibrantDark,
                .aqua,
                .vibrantLight,
            ]) ?? appearance.name
            let resolvedName = highContrastNames.contains(appearance.name) && !highContrastNames.contains(match)
                ? appearance.name
                : match
            return monochromeColor(
                for: resolvedName,
                lightAlpha: lightAlpha,
                darkAlpha: darkAlpha,
                highContrastLightAlpha: highContrastLightAlpha,
                highContrastDarkAlpha: highContrastDarkAlpha
            )
        }
    }
}
