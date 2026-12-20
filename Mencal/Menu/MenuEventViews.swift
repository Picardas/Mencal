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
    var onHoverEntered: (() -> Void)?

    var showsHighlight: Bool {
        let isItemHighlighted = (enclosingMenuItem?.view === self) && (enclosingMenuItem?.isHighlighted == true)
        return isHovered || isPressed || isMenuHighlighted || isItemHighlighted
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
        onHoverEntered?()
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

    func setHovered(_ hovered: Bool) {
        guard isHovered != hovered else { return }
        isHovered = hovered
        needsDisplay = true
    }

    func clearHover() {
        setHovered(false)
    }

    func shouldHandlePress(at point: CGPoint) -> Bool {
        bounds.contains(point)
    }

    func activateOnPress() {}

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        guard shouldHandlePress(at: point) else { return }
        setPressed(true)
    }

    override func mouseDragged(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        setPressed(shouldHandlePress(at: point))
    }

    override func mouseUp(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        let shouldActivate = shouldHandlePress(at: point)
        setPressed(false)
        if shouldActivate {
            activateOnPress()
        }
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

        let attributed = NSAttributedString.twoToneHeader(
            full: full,
            emphasizedRange: emphasizedRange,
            baseFont: .systemFont(ofSize: 12, weight: .regular),
            baseColor: .secondaryLabelColor,
            emphasizedFont: .systemFont(ofSize: 12.5, weight: .semibold),
            emphasizedColor: .labelColor,
            spaceKern: 2.5
        )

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

/// Concept 3 two-tone day subheader inside `Upcoming` with a 7 pt gap and extending 1 pt
/// hairline rule to the trailing inset (`20 pt` first, `24 pt` subsequent).
final class UpcomingDayHeaderView: NSView {
    static let firstHeight: CGFloat = 20
    static let subsequentHeight: CGFloat = 24
    private static let horizontalInset: CGFloat = 14
    private static let ruleGap: CGFloat = 7

    private let fullTitle: String
    private let preferredSize: NSSize
    private let label: NSTextField
    private let ruleView = HairlineRuleView()

    override var intrinsicContentSize: NSSize { preferredSize }
    override var allowsVibrancy: Bool { true }
    override var isFlipped: Bool { true }
    override var userInterfaceLayoutDirection: NSUserInterfaceLayoutDirection {
        didSet { propagateLayoutDirectionToSubviews(userInterfaceLayoutDirection) }
    }

    var displayedAttributedString: NSAttributedString { label.attributedStringValue }
    var labelFrameInSelf: NSRect { convert(label.alignmentRect(forFrame: label.bounds), from: label) }
    var ruleFrameInSelf: NSRect { convert(ruleView.bounds, from: ruleView) }

    init(full: String, emphasizedRange: Range<String.Index>?, width: CGFloat, isFirst: Bool) {
        self.fullTitle = full

        let attributed = NSAttributedString.twoToneHeader(
            full: full,
            emphasizedRange: emphasizedRange,
            baseFont: .systemFont(ofSize: 11, weight: .regular),
            baseColor: .tertiaryLabelColor,
            emphasizedFont: .systemFont(ofSize: 11, weight: .semibold),
            emphasizedColor: .secondaryLabelColor,
            spaceKern: 0.75
        )

        let label = NSTextField(labelWithAttributedString: attributed)
        label.alignment = .natural
        label.lineBreakMode = .byTruncatingTail
        label.maximumNumberOfLines = 1
        label.cell?.truncatesLastVisibleLine = true
        label.setContentHuggingPriority(.defaultHigh, for: .horizontal)
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        label.setContentHuggingPriority(.required, for: .vertical)
        label.setContentCompressionResistancePriority(.required, for: .vertical)
        label.translatesAutoresizingMaskIntoConstraints = false
        self.label = label

        ruleView.setContentHuggingPriority(.defaultLow, for: .horizontal)
        ruleView.setContentCompressionResistancePriority(NSLayoutConstraint.Priority(249), for: .horizontal)
        ruleView.setContentHuggingPriority(.required, for: .vertical)
        ruleView.setContentCompressionResistancePriority(.required, for: .vertical)
        ruleView.translatesAutoresizingMaskIntoConstraints = false

        let height = isFirst ? Self.firstHeight : Self.subsequentHeight
        let topInset: CGFloat = isFirst ? 3 : 7
        let slotMidY: CGFloat = isFirst ? 10 : 14
        let preferredSize = NSSize(width: width, height: height)
        self.preferredSize = preferredSize
        super.init(frame: NSRect(origin: .zero, size: preferredSize))
        autoresizingMask = [.width]

        addSubview(label)
        addSubview(ruleView)

        let centerYConstraint = label.centerYAnchor.constraint(equalTo: topAnchor, constant: slotMidY)
        centerYConstraint.priority = NSLayoutConstraint.Priority(998)
        let topBound = label.topAnchor.constraint(greaterThanOrEqualTo: topAnchor, constant: topInset)
        topBound.priority = NSLayoutConstraint.Priority(749)
        let bottomBound = label.bottomAnchor.constraint(lessThanOrEqualTo: bottomAnchor, constant: -3)
        bottomBound.priority = NSLayoutConstraint.Priority(749)

        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Self.horizontalInset),
            centerYConstraint,
            topBound,
            bottomBound,

            ruleView.leadingAnchor.constraint(equalTo: label.trailingAnchor, constant: Self.ruleGap),
            ruleView.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -Self.horizontalInset),
            ruleView.centerYAnchor.constraint(equalTo: label.centerYAnchor),
            ruleView.heightAnchor.constraint(equalToConstant: 1),
            ruleView.widthAnchor.constraint(greaterThanOrEqualToConstant: 0),
        ])
        pinPreferredSize(preferredSize)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    // MARK: - Accessibility

    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .staticText }
    override func accessibilityLabel() -> String? { fullTitle }
    override func accessibilityChildren() -> [Any]? { [] }
}

private final class HairlineRuleView: NSView {
    nonisolated static let ruleSpec = MonochromeSpec(
        lightAlpha: 0.08,
        darkAlpha: 0.09,
        highContrastLightAlpha: 0.22,
        highContrastDarkAlpha: 0.22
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

    override func activateOnPress() {
        toggle()
    }

    func setExpanded(_ expanded: Bool) {
        guard isExpanded != expanded else { return }
        isExpanded = expanded
        updateTitleDisplay()
        chevronView.image = Self.chevronImage(expanded: isExpanded, style: style)
        NSAccessibility.post(element: self, notification: .valueChanged)
    }

    func toggle() {
        setExpanded(!isExpanded)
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

    private static let sectionExpandedChevron = makeChevronImage(expanded: true, style: .section)
    private static let sectionCollapsedChevron = makeChevronImage(expanded: false, style: .section)
    private static let subordinateExpandedChevron = makeChevronImage(expanded: true, style: .subordinate)
    private static let subordinateCollapsedChevron = makeChevronImage(expanded: false, style: .subordinate)

    private static func makeChevronImage(expanded: Bool, style: Style) -> NSImage? {
        let name = expanded ? "chevron.down" : "chevron.forward"
        let config = NSImage.SymbolConfiguration(pointSize: style.chevronPointSize, weight: .medium)
        return NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(config)
    }

    private static func chevronImage(expanded: Bool, style: Style) -> NSImage? {
        switch (style, expanded) {
        case (.section, true): sectionExpandedChevron
        case (.section, false): sectionCollapsedChevron
        case (.subordinate, true): subordinateExpandedChevron
        case (.subordinate, false): subordinateCollapsedChevron
        }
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

    static func rowHeight(hasLocation: Bool) -> CGFloat {
        hasLocation ? twoLineHeight : singleLineHeight
    }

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

        let participationTitle = event.participationBadgeTitle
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

    override func shouldHandlePress(at point: CGPoint) -> Bool {
        let insideJoin = joinButton.map { !$0.isHidden && $0.frame.contains(point) } ?? false
        return bounds.contains(point) && !insideJoin
    }

    override func activateOnPress() {
        openEvent()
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

/// Single-line Concept 3 upcoming event row (`28 pt`, or `38 pt` with a Differentiate Without
/// Color calendar line): 2.5 pt capsule color bar, 12 pt medium title (softened for
/// tentative/pending) + optional width-gated status badge & `video.fill` cue, and trailing
/// `[Venue | Time]` with a `1×10 pt` divider tick.
final class UpcomingEventMenuItemView: MenuPillHighlightView, MenuEventRowView {
    private nonisolated static let tickSpec = MonochromeSpec(
        lightAlpha: 0.15,
        darkAlpha: 0.16,
        highContrastLightAlpha: 0.30,
        highContrastDarkAlpha: 0.30
    )
    private static let tickColor = tickSpec.dynamicColor

    private static let horizontalInset: CGFloat = 14
    private static let verticalBarInset: CGFloat = 6
    private static let barWidth: CGFloat = 2.5
    private static let barToContentGap: CGFloat = 8.5
    private static let singleLineHeight: CGFloat = 28
    private static let withCalendarLineHeight: CGFloat = 38

    static func rowHeight(hasCalendarLine: Bool) -> CGFloat {
        hasCalendarLine ? withCalendarLineHeight : singleLineHeight
    }

    private static let videoSymbolImage: NSImage? = {
        let config = NSImage.SymbolConfiguration(pointSize: 9.5, weight: .regular)
        return NSImage(systemSymbolName: "video.fill", accessibilityDescription: nil)?
            .withSymbolConfiguration(config)
    }()

    override var pillCornerRadius: CGFloat { 8 }

    let event: CalendarEvent
    private let dayLabel: String
    let timeText: String
    let spokenTimeText: String
    let venueText: String?
    let statusBadgeTitle: String?

    private let barView: MenuColorBarView
    private let titleLabel: NSTextField
    private let titleStack: NSStackView
    private let timeLabel: NSTextField
    private let videoIconView: NSImageView?
    private let venueLabel: NSTextField?
    private let separatorTick: MenuColorBarView?
    private let calendarLabel: NSTextField?
    private let preferredSize: NSSize
    var onOpenEvent: ((CalendarEvent) -> Void)?

    override var intrinsicContentSize: NSSize { preferredSize }

    var hasVideoIcon: Bool { videoIconView != nil }
    var hasSeparatorTick: Bool { separatorTick != nil }
    var displayedCalendarTitle: String? { calendarLabel?.stringValue }
    var renderedBadgeTitles: [String] {
        titleStack.arrangedSubviews.compactMap { ($0 as? MenuCapsuleBadgeView)?.title }
    }
    var colorBarFrame: CGRect { barView.frame }
    var titleLabelFrameInSelf: NSRect { convert(titleLabel.alignmentRect(forFrame: titleLabel.bounds), from: titleLabel) }
    var timeLabelFrameInSelf: NSRect { convert(timeLabel.alignmentRect(forFrame: timeLabel.bounds), from: timeLabel) }
    var venueLabelFrameInSelf: NSRect? { venueLabel.map { convert($0.alignmentRect(forFrame: $0.bounds), from: $0) } }
    var separatorTickFrameInSelf: CGRect? { separatorTick.map { convert($0.bounds, from: $0) } }

    init(
        event: CalendarEvent,
        dayLabel: String,
        timeText: String,
        spokenTimeText: String? = nil,
        venueText: String? = nil,
        namesCalendar: Bool,
        width: CGFloat,
        onOpenEvent: @escaping (CalendarEvent) -> Void
    ) {
        self.event = event
        self.dayLabel = dayLabel
        self.timeText = timeText
        self.spokenTimeText = spokenTimeText ?? timeText
        let resolvedVenue = venueText.flatMap { $0.isEmpty ? nil : $0 }
        self.venueText = resolvedVenue
        self.onOpenEvent = onOpenEvent
        let participationTitle = event.participationBadgeTitle
        self.statusBadgeTitle = participationTitle

        let showCalendarLine = namesCalendar && !event.calendarTitle.isEmpty
        let height = Self.rowHeight(hasCalendarLine: showCalendarLine)
        let preferredSize = NSSize(width: width, height: height)
        self.preferredSize = preferredSize

        let isUnconfirmed = event.participation == .tentative || event.participation == .pending
        let barColor = (NSColor(cgColor: event.color) ?? .controlAccentColor)
            .dynamicWithAlpha(isUnconfirmed ? 0.45 : 0.90)
        let barView = MenuColorBarView(color: barColor)
        barView.translatesAutoresizingMaskIntoConstraints = false
        self.barView = barView

        let titleLabel = NSTextField(labelWithString: event.title)
        titleLabel.font = .systemFont(ofSize: 12, weight: isUnconfirmed ? .regular : .medium)
        titleLabel.textColor = NSColor.dynamicLabel(
            alpha: isUnconfirmed ? 0.80 : 0.90,
            highContrastAlpha: isUnconfirmed ? 0.95 : 1.0
        )
        titleLabel.alignment = .natural
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.maximumNumberOfLines = 1
        titleLabel.cell?.truncatesLastVisibleLine = true
        titleLabel.setContentHuggingPriority(NSLayoutConstraint.Priority(749), for: .horizontal)
        titleLabel.setContentCompressionResistancePriority(NSLayoutConstraint.Priority(749), for: .horizontal)
        titleLabel.setContentHuggingPriority(.defaultHigh, for: .vertical)
        titleLabel.setContentCompressionResistancePriority(.required, for: .vertical)
        self.titleLabel = titleLabel

        let timeField = NSTextField(labelWithString: timeText)
        timeField.font = .monospacedDigitSystemFont(ofSize: 11, weight: .regular)
        timeField.textColor = .secondaryLabelColor
        timeField.alignment = .natural
        timeField.lineBreakMode = .byTruncatingTail
        timeField.maximumNumberOfLines = 1
        timeField.cell?.truncatesLastVisibleLine = true
        timeField.setContentCompressionResistancePriority(NSLayoutConstraint.Priority(751), for: .horizontal)
        timeField.setContentHuggingPriority(.required, for: .horizontal)
        timeField.setContentCompressionResistancePriority(.required, for: .vertical)
        timeField.setContentHuggingPriority(.required, for: .vertical)
        timeField.translatesAutoresizingMaskIntoConstraints = false
        self.timeLabel = timeField

        let contentWidth = width - Self.horizontalInset * 2 - Self.barWidth - Self.barToContentGap
        let timeWidth = max(31, ceil(timeField.intrinsicContentSize.width))
        let minGapToTime: CGFloat = 8
        var extrasWidth: CGFloat = 0

        var includedVideo: NSImageView?
        if event.meetingURL != nil {
            let iconView = NSImageView()
            iconView.image = Self.videoSymbolImage
            iconView.contentTintColor = .tertiaryLabelColor
            iconView.imageScaling = .scaleProportionallyDown
            iconView.setContentCompressionResistancePriority(.required, for: .horizontal)
            iconView.setContentHuggingPriority(.required, for: .horizontal)
            iconView.setContentCompressionResistancePriority(.required, for: .vertical)
            iconView.setContentHuggingPriority(.required, for: .vertical)
            let videoReserve = 5 + max(0, ceil(iconView.intrinsicContentSize.width))
            if contentWidth - timeWidth - minGapToTime - extrasWidth - videoReserve >= 32 {
                includedVideo = iconView
                extrasWidth += videoReserve
            }
        }
        self.videoIconView = includedVideo

        var includedBadge: MenuCapsuleBadgeView?
        if let participationTitle {
            let badge = MenuCapsuleBadgeView(
                title: participationTitle,
                textColor: .secondaryLabelColor,
                fillColor: .quaternaryLabelColor
            )
            badge.setContentCompressionResistancePriority(.required, for: .horizontal)
            badge.setContentHuggingPriority(.required, for: .horizontal)
            badge.setContentCompressionResistancePriority(.required, for: .vertical)
            badge.setContentHuggingPriority(.required, for: .vertical)
            let badgeReserve = 5 + max(0, ceil(badge.fittingSize.width))
            if contentWidth - timeWidth - minGapToTime - extrasWidth - badgeReserve >= 40 {
                includedBadge = badge
                extrasWidth += badgeReserve
            }
        }

        var titleViews: [NSView] = [titleLabel]
        if let includedBadge { titleViews.append(includedBadge) }
        if let includedVideo { titleViews.append(includedVideo) }
        let titleStack = NSStackView(views: titleViews)
        titleStack.orientation = .horizontal
        titleStack.alignment = .centerY
        titleStack.spacing = 5
        titleStack.setContentHuggingPriority(NSLayoutConstraint.Priority(749), for: .horizontal)
        titleStack.setContentCompressionResistancePriority(NSLayoutConstraint.Priority(749), for: .horizontal)
        titleStack.setContentHuggingPriority(.defaultHigh, for: .vertical)
        titleStack.setContentCompressionResistancePriority(.required, for: .vertical)
        titleStack.translatesAutoresizingMaskIntoConstraints = false
        self.titleStack = titleStack

        let venueClusterChrome: CGFloat = 21
        let availableForTitleTextAndLoc = contentWidth - timeWidth - extrasWidth - venueClusterChrome
        let maxLocationWidth: CGFloat = width >= 310 ? 94 : 84
        var locationCap: CGFloat = 0
        var createdVenueLabel: NSTextField?
        var createdTick: MenuColorBarView?
        if let resolvedVenue, availableForTitleTextAndLoc >= 120 {
            locationCap = min(maxLocationWidth, availableForTitleTextAndLoc - 84)
            let venueField = NSTextField(labelWithString: resolvedVenue)
            venueField.font = .systemFont(ofSize: 11, weight: .regular)
            venueField.textColor = .tertiaryLabelColor
            venueField.alignment = .natural
            venueField.lineBreakMode = .byTruncatingTail
            venueField.maximumNumberOfLines = 1
            venueField.cell?.truncatesLastVisibleLine = true
            venueField.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            venueField.setContentHuggingPriority(.defaultHigh, for: .horizontal)
            venueField.setContentCompressionResistancePriority(.required, for: .vertical)
            venueField.setContentHuggingPriority(.required, for: .vertical)
            venueField.translatesAutoresizingMaskIntoConstraints = false
            createdVenueLabel = venueField

            let tick = MenuColorBarView(color: Self.tickColor)
            tick.setContentCompressionResistancePriority(.required, for: .horizontal)
            tick.setContentHuggingPriority(.required, for: .horizontal)
            tick.setContentCompressionResistancePriority(.required, for: .vertical)
            tick.setContentHuggingPriority(.required, for: .vertical)
            tick.translatesAutoresizingMaskIntoConstraints = false
            createdTick = tick
        }
        self.venueLabel = createdVenueLabel
        self.separatorTick = createdTick

        let calLabel: NSTextField?
        if showCalendarLine {
            let field = NSTextField(labelWithString: event.calendarTitle)
            field.font = .systemFont(ofSize: 10.5, weight: .regular)
            field.textColor = .tertiaryLabelColor
            field.alignment = .natural
            field.lineBreakMode = .byTruncatingTail
            field.maximumNumberOfLines = 1
            field.cell?.truncatesLastVisibleLine = true
            field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            field.translatesAutoresizingMaskIntoConstraints = false
            calLabel = field
        } else {
            calLabel = nil
        }
        self.calendarLabel = calLabel

        super.init(frame: NSRect(origin: .zero, size: preferredSize))

        addSubview(barView)

        let topRow = NSView()
        topRow.translatesAutoresizingMaskIntoConstraints = false
        topRow.addSubview(titleStack)
        topRow.addSubview(timeField)

        let topRowHeight = topRow.heightAnchor.constraint(equalToConstant: 0)
        topRowHeight.priority = NSLayoutConstraint.Priority(50)
        let minTimeWidth = timeField.widthAnchor.constraint(greaterThanOrEqualToConstant: 31)
        minTimeWidth.priority = NSLayoutConstraint.Priority(751)

        var rowConstraints: [NSLayoutConstraint] = [
            topRowHeight,
            titleStack.leadingAnchor.constraint(equalTo: topRow.leadingAnchor),
            titleStack.topAnchor.constraint(greaterThanOrEqualTo: topRow.topAnchor),
            titleStack.bottomAnchor.constraint(lessThanOrEqualTo: topRow.bottomAnchor),
            titleStack.centerYAnchor.constraint(equalTo: topRow.centerYAnchor),

            timeField.trailingAnchor.constraint(equalTo: topRow.trailingAnchor),
            timeField.firstBaselineAnchor.constraint(equalTo: titleLabel.firstBaselineAnchor),
            minTimeWidth,
        ]

        if let createdVenueLabel, let createdTick {
            topRow.addSubview(createdVenueLabel)
            topRow.addSubview(createdTick)
            let minVenueWidth = min(36, max(0, ceil(createdVenueLabel.intrinsicContentSize.width)))
            rowConstraints += [
                createdTick.widthAnchor.constraint(equalToConstant: 1),
                createdTick.heightAnchor.constraint(equalToConstant: 10),
                createdTick.centerYAnchor.constraint(equalTo: titleLabel.centerYAnchor),
                createdTick.trailingAnchor.constraint(equalTo: timeField.leadingAnchor, constant: -6),

                createdVenueLabel.firstBaselineAnchor.constraint(equalTo: titleLabel.firstBaselineAnchor),
                createdVenueLabel.trailingAnchor.constraint(equalTo: createdTick.leadingAnchor, constant: -6),
                createdVenueLabel.widthAnchor.constraint(greaterThanOrEqualToConstant: minVenueWidth),
                createdVenueLabel.widthAnchor.constraint(lessThanOrEqualToConstant: locationCap),
                titleStack.trailingAnchor.constraint(lessThanOrEqualTo: createdVenueLabel.leadingAnchor, constant: -8),
            ]
        } else {
            rowConstraints.append(
                titleStack.trailingAnchor.constraint(lessThanOrEqualTo: timeField.leadingAnchor, constant: -8)
            )
        }
        NSLayoutConstraint.activate(rowConstraints)

        var constraints: [NSLayoutConstraint] = [
            barView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Self.horizontalInset),
            barView.topAnchor.constraint(equalTo: topAnchor, constant: Self.verticalBarInset),
            barView.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -Self.verticalBarInset),
            barView.widthAnchor.constraint(equalToConstant: Self.barWidth),
        ]

        if let calLabel {
            let column = NSStackView(views: [topRow, calLabel])
            column.orientation = .vertical
            column.alignment = .leading
            column.spacing = 1
            column.translatesAutoresizingMaskIntoConstraints = false
            addSubview(column)

            constraints += [
                column.leadingAnchor.constraint(equalTo: barView.trailingAnchor, constant: Self.barToContentGap),
                column.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -Self.horizontalInset),
                column.centerYAnchor.constraint(equalTo: centerYAnchor),
                topRow.widthAnchor.constraint(equalTo: column.widthAnchor),
                calLabel.trailingAnchor.constraint(lessThanOrEqualTo: column.trailingAnchor),
            ]
        } else {
            addSubview(topRow)
            constraints += [
                topRow.leadingAnchor.constraint(equalTo: barView.trailingAnchor, constant: Self.barToContentGap),
                topRow.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -Self.horizontalInset),
                topRow.centerYAnchor.constraint(equalTo: centerYAnchor),
            ]
        }

        NSLayoutConstraint.activate(constraints)
        pinPreferredSize(preferredSize)
    }

    override func activateOnPress() {
        openEvent()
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
        parts.append(spokenTimeText)
        if event.meetingURL != nil {
            parts.append(String(localized: "Video call"))
        }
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

/// Hosts expanded Upcoming day headers and rows inside a height-constrained `NSScrollView`
/// so overflowing weeks scroll smoothly inside the menu while Today and the footer stay pinned.
final class UpcomingScrollMenuItemView: NSView {
    private final class FlippedDocumentView: NSView {
        override var isFlipped: Bool { true }
        override var allowsVibrancy: Bool { true }
    }

    let contentHeight: CGFloat
    let minViewportHeight: CGFloat
    private(set) var viewportHeight: CGFloat
    let scrollView: NSScrollView
    let headerViews: [UpcomingDayHeaderView]
    let rowViews: [UpcomingEventMenuItemView]
    private let rowHeaderIndex: [Int?]
    private(set) var selectedIndex: Int?
    private var preferredSize: NSSize
    private var widthConstraint: NSLayoutConstraint?
    private var heightConstraint: NSLayoutConstraint?
    private let topEdgeRule = HairlineRuleView()
    private let bottomEdgeRule = HairlineRuleView()
    private var boundsObserver: (any NSObjectProtocol)?

    override var intrinsicContentSize: NSSize { preferredSize }
    override var allowsVibrancy: Bool { true }
    override var isFlipped: Bool { true }
    override var userInterfaceLayoutDirection: NSUserInterfaceLayoutDirection {
        didSet { propagateLayoutDirectionToSubviews(userInterfaceLayoutDirection) }
    }

    var currentScrollOffsetY: CGFloat { scrollView.contentView.bounds.origin.y }
    var canScrollUp: Bool { currentScrollOffsetY > 0.5 }
    var canScrollDown: Bool { currentScrollOffsetY + viewportHeight < contentHeight - 0.5 }
    var topEdgeRuleHidden: Bool { topEdgeRule.isHidden }
    var bottomEdgeRuleHidden: Bool { bottomEdgeRule.isHidden }

    init(
        groups: [(header: UpcomingDayHeaderView, rows: [UpcomingEventMenuItemView])],
        width: CGFloat,
        viewportHeight: CGFloat,
        minViewportHeight: CGFloat
    ) {
        let documentView = FlippedDocumentView()
        var collectedHeaders: [UpcomingDayHeaderView] = []
        var collectedRows: [UpcomingEventMenuItemView] = []
        var headerForRow: [Int?] = []
        var y: CGFloat = 0

        for group in groups where !group.rows.isEmpty {
            let headerIndex = collectedHeaders.count
            let header = group.header
            let headerHeight = header.frame.height > 0 ? header.frame.height : header.fittingSize.height
            header.frame = NSRect(x: 0, y: y, width: width, height: headerHeight)
            header.autoresizingMask = [.width]
            documentView.addSubview(header)
            collectedHeaders.append(header)
            y += headerHeight

            for (rowOffset, row) in group.rows.enumerated() {
                let rowHeight = row.frame.height > 0 ? row.frame.height : row.fittingSize.height
                row.frame = NSRect(x: 0, y: y, width: width, height: rowHeight)
                row.autoresizingMask = [.width]
                documentView.addSubview(row)
                collectedRows.append(row)
                headerForRow.append(rowOffset == 0 ? headerIndex : nil)
                y += rowHeight
            }
        }

        let clampedMin = max(1, floor(minViewportHeight))
        let clampedViewport = max(1, floor(viewportHeight))
        let size = NSSize(width: width, height: clampedViewport)

        self.contentHeight = y
        self.minViewportHeight = clampedMin
        self.viewportHeight = clampedViewport
        self.headerViews = collectedHeaders
        self.rowViews = collectedRows
        self.rowHeaderIndex = headerForRow
        self.preferredSize = size

        documentView.frame = NSRect(x: 0, y: 0, width: width, height: y)

        let scrollView = NSScrollView(frame: NSRect(origin: .zero, size: size))
        scrollView.drawsBackground = false
        scrollView.contentView.drawsBackground = false
        scrollView.contentView.postsBoundsChangedNotifications = true
        scrollView.borderType = .noBorder
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.scrollerStyle = .overlay
        scrollView.automaticallyAdjustsContentInsets = false
        scrollView.contentInsets = NSEdgeInsetsZero
        scrollView.horizontalScrollElasticity = .none
        scrollView.verticalScrollElasticity = .allowed
        scrollView.documentView = documentView
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        self.scrollView = scrollView

        topEdgeRule.translatesAutoresizingMaskIntoConstraints = false
        bottomEdgeRule.translatesAutoresizingMaskIntoConstraints = false

        super.init(frame: NSRect(origin: .zero, size: size))
        autoresizingMask = [.width]

        addSubview(scrollView)
        addSubview(topEdgeRule)
        addSubview(bottomEdgeRule)

        let widthConstraint = widthAnchor.constraint(equalToConstant: width)
        widthConstraint.priority = NSLayoutConstraint.Priority(999)
        let heightConstraint = heightAnchor.constraint(equalToConstant: clampedViewport)
        heightConstraint.priority = NSLayoutConstraint.Priority(999)
        self.widthConstraint = widthConstraint
        self.heightConstraint = heightConstraint

        NSLayoutConstraint.activate([
            widthConstraint,
            heightConstraint,

            scrollView.leadingAnchor.constraint(equalTo: leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: trailingAnchor),
            scrollView.topAnchor.constraint(equalTo: topAnchor),
            scrollView.bottomAnchor.constraint(equalTo: bottomAnchor),

            topEdgeRule.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14),
            topEdgeRule.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -14),
            topEdgeRule.topAnchor.constraint(equalTo: topAnchor),
            topEdgeRule.heightAnchor.constraint(equalToConstant: 1),

            bottomEdgeRule.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14),
            bottomEdgeRule.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -14),
            bottomEdgeRule.bottomAnchor.constraint(equalTo: bottomAnchor),
            bottomEdgeRule.heightAnchor.constraint(equalToConstant: 1),
        ])

        for row in rowViews {
            row.onHoverEntered = { [weak self, weak row] in
                guard let self, let row else { return }
                self.selectedIndex = nil
                for other in self.rowViews where other !== row {
                    other.setMenuHighlighted(false)
                    other.clearHover()
                }
                row.setMenuHighlighted(false)
            }
        }

        scrollToOffsetY(0)

        boundsObserver = NotificationCenter.default.addObserver(
            forName: NSView.boundsDidChangeNotification,
            object: scrollView.contentView,
            queue: nil
        ) { [weak self] _ in
            if Thread.isMainThread {
                MainActor.assumeIsolated { self?.handleScrollBoundsChanged() }
            } else {
                Task { @MainActor [weak self] in self?.handleScrollBoundsChanged() }
            }
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    isolated deinit {
        if let boundsObserver {
            NotificationCenter.default.removeObserver(boundsObserver)
        }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil {
            scrollToOffsetY(0)
            if contentHeight > viewportHeight + 0.5 {
                scrollView.flashScrollers()
            }
        } else {
            clearSelectionAndHover()
        }
    }

    func scrollToOffsetY(_ y: CGFloat) {
        let maxOffset = max(0, contentHeight - viewportHeight)
        let clamped = min(max(y, 0), maxOffset)
        scrollView.contentView.scroll(to: NSPoint(x: 0, y: clamped))
        scrollView.reflectScrolledClipView(scrollView.contentView)
        updateEdgeRules()
    }

    func setViewportHeight(_ newHeight: CGFloat) {
        let clamped = max(1, floor(newHeight))
        viewportHeight = clamped
        preferredSize = NSSize(width: preferredSize.width, height: clamped)
        heightConstraint?.constant = clamped
        setFrameSize(preferredSize)
        scrollView.frame = NSRect(origin: .zero, size: preferredSize)
        invalidateIntrinsicContentSize()
        scrollToOffsetY(currentScrollOffsetY)
    }

    func selectBoundary(fromBottom: Bool) {
        guard !rowViews.isEmpty else { return }
        let index = fromBottom ? rowViews.count - 1 : 0
        applySelection(index)
        scrollRowIntoView(at: index)
    }

    @discardableResult
    func stepSelection(by delta: Int) -> Bool {
        guard !rowViews.isEmpty, delta != 0 else { return false }
        let current = selectedIndex ?? rowViews.firstIndex(where: \.isHovered)
        guard let current else {
            let index = delta > 0 ? 0 : rowViews.count - 1
            applySelection(index)
            scrollRowIntoView(at: index)
            return true
        }
        let next = current + delta
        guard rowViews.indices.contains(next) else {
            clearSelectionAndHover()
            return false
        }
        applySelection(next)
        scrollRowIntoView(at: next)
        return true
    }

    @discardableResult
    func activateSelectedEvent() -> Bool {
        guard let index = selectedIndex ?? rowViews.firstIndex(where: \.isHovered),
              rowViews.indices.contains(index)
        else { return false }
        rowViews[index].openEvent()
        return true
    }

    func clearSelectionAndHover() {
        selectedIndex = nil
        for row in rowViews {
            row.setMenuHighlighted(false)
            row.clearHover()
        }
    }

    private func applySelection(_ index: Int) {
        selectedIndex = index
        for (i, row) in rowViews.enumerated() {
            row.clearHover()
            row.setMenuHighlighted(i == index)
        }
    }

    private func scrollRowIntoView(at index: Int) {
        guard rowViews.indices.contains(index) else { return }
        if index == 0 {
            scrollToOffsetY(0)
            return
        }
        let rowFrame = rowViews[index].frame
        var targetTop = rowFrame.minY
        if let headerIndex = rowHeaderIndex[index], headerViews.indices.contains(headerIndex) {
            targetTop = min(targetTop, headerViews[headerIndex].frame.minY)
        }
        let targetBottom = rowFrame.maxY
        let visibleTop = currentScrollOffsetY
        let visibleBottom = visibleTop + viewportHeight
        if targetTop < visibleTop {
            scrollToOffsetY(targetTop)
        } else if targetBottom > visibleBottom {
            scrollToOffsetY(targetBottom - viewportHeight)
        }
    }

    private func updateEdgeRules() {
        topEdgeRule.isHidden = !canScrollUp
        bottomEdgeRule.isHidden = !canScrollDown
    }

    private func handleScrollBoundsChanged() {
        updateEdgeRules()
        guard let window, let documentView = scrollView.documentView else { return }
        let clipView = scrollView.contentView
        let clipPoint = clipView.convert(window.mouseLocationOutsideOfEventStream, from: nil)
        guard clipView.bounds.contains(clipPoint) else {
            for row in rowViews { row.clearHover() }
            return
        }
        let docPoint = documentView.convert(clipPoint, from: clipView)
        let matched = rowViews.first { $0.frame.contains(docPoint) }
        for row in rowViews {
            row.setHovered(row === matched)
        }
        if matched != nil {
            selectedIndex = nil
            for row in rowViews {
                row.setMenuHighlighted(false)
            }
        }
    }
}

private extension NSAttributedString {
    static func twoToneHeader(
        full: String,
        emphasizedRange: Range<String.Index>?,
        baseFont: NSFont,
        baseColor: NSColor,
        emphasizedFont: NSFont,
        emphasizedColor: NSColor,
        spaceKern: CGFloat
    ) -> NSAttributedString {
        let attributed = NSMutableAttributedString(
            string: full,
            attributes: [
                .font: baseFont,
                .foregroundColor: baseColor,
            ]
        )
        if let emphasizedRange {
            let nsRange = NSRange(emphasizedRange, in: full)
            attributed.addAttributes(
                [
                    .font: emphasizedFont,
                    .foregroundColor: emphasizedColor,
                ],
                range: nsRange
            )
            if emphasizedRange.upperBound < full.endIndex,
               full[emphasizedRange.upperBound] == " " {
                let spaceRange = NSRange(
                    emphasizedRange.upperBound..<full.index(after: emphasizedRange.upperBound),
                    in: full
                )
                attributed.addAttribute(.kern, value: spaceKern, range: spaceRange)
            }
        }
        return attributed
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

private nonisolated extension NSAppearance {
    static let highContrastNames: Set<NSAppearance.Name> = [
        .accessibilityHighContrastAqua,
        .accessibilityHighContrastDarkAqua,
        .accessibilityHighContrastVibrantLight,
        .accessibilityHighContrastVibrantDark,
    ]

    var resolvedAppearanceName: NSAppearance.Name {
        let match = bestMatch(from: [
            .accessibilityHighContrastAqua,
            .accessibilityHighContrastDarkAqua,
            .accessibilityHighContrastVibrantLight,
            .accessibilityHighContrastVibrantDark,
            .darkAqua,
            .vibrantDark,
            .aqua,
            .vibrantLight,
        ]) ?? name
        return Self.highContrastNames.contains(name) && !Self.highContrastNames.contains(match)
            ? name
            : match
    }

    var isHighContrastAppearance: Bool {
        Self.highContrastNames.contains(resolvedAppearanceName)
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
            monochromeColor(
                for: appearance.resolvedAppearanceName,
                lightAlpha: lightAlpha,
                darkAlpha: darkAlpha,
                highContrastLightAlpha: highContrastLightAlpha,
                highContrastDarkAlpha: highContrastDarkAlpha
            )
        }
    }

    /// Dynamic label-tinted ink preserving High Contrast boost across appearances.
    static func dynamicLabel(alpha: CGFloat, highContrastAlpha: CGFloat) -> NSColor {
        NSColor(name: nil) { appearance in
            let targetAlpha = appearance.isHighContrastAppearance ? highContrastAlpha : alpha
            var resolved = NSColor.labelColor
            appearance.performAsCurrentDrawingAppearance {
                resolved = (NSColor.labelColor.usingColorSpace(.sRGB) ?? NSColor.labelColor)
                    .withAlphaComponent(targetAlpha)
            }
            return resolved
        }
    }
}
