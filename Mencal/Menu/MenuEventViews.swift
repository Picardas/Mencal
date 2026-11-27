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

/// Primary two-tone section header for the selected day (`Today` in label ink, date in secondary
/// ink), anchoring the top of the agenda above both empty states and collapsed upcoming sections.
private extension NSView {
    func pinPreferredSize(_ size: NSSize) {
        let widthConstraint = widthAnchor.constraint(equalToConstant: size.width)
        widthConstraint.priority = NSLayoutConstraint.Priority(999)
        let heightConstraint = heightAnchor.constraint(equalToConstant: size.height)
        heightConstraint.priority = NSLayoutConstraint.Priority(999)
        NSLayoutConstraint.activate([widthConstraint, heightConstraint])
    }
}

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

/// Muted sentence-case day sub-header nested inside `Upcoming`.
final class MenuSubheaderView: NSView {
    private let titleText: String
    private let preferredSize: NSSize
    private let label: NSTextField

    override var intrinsicContentSize: NSSize { preferredSize }
    override var allowsVibrancy: Bool { true }
    override var isFlipped: Bool { true }

    init(title: String, width: CGFloat, leadingInset: CGFloat = 14, isFirst: Bool) {
        self.titleText = title

        label = NSTextField(labelWithString: title)
        label.font = .systemFont(ofSize: 11, weight: .medium)
        label.textColor = .tertiaryLabelColor
        label.lineBreakMode = .byTruncatingTail
        label.maximumNumberOfLines = 1
        label.cell?.truncatesLastVisibleLine = true
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        label.translatesAutoresizingMaskIntoConstraints = false

        let height: CGFloat = isFirst ? 20 : 24
        let topPad: CGFloat = isFirst ? 2 : 6
        let preferredSize = NSSize(width: width, height: height)
        self.preferredSize = preferredSize
        super.init(frame: NSRect(origin: .zero, size: preferredSize))
        autoresizingMask = [.width]

        addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: leadingInset),
            label.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -14),
            label.topAnchor.constraint(equalTo: topAnchor, constant: topPad),
            label.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -2),
        ])
        pinPreferredSize(preferredSize)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .staticText }
    override func accessibilityLabel() -> String? { titleText }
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
final class EventMenuItemView: MenuPillHighlightView {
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
}

/// Compact single-line upcoming event row (`28 pt` tall):
/// muted 2 pt bar on the 14 pt grid, title on the left, and right-clustered `Location | Time`.
final class CompactUpcomingEventView: MenuPillHighlightView {
    private static let leadingInset: CGFloat = 14
    private static let trailingInset: CGFloat = 14
    private static let barWidth: CGFloat = 2
    private static let barToContentGap: CGFloat = 9
    private static let singleLineHeight: CGFloat = 28
    private static let withCalendarLineHeight: CGFloat = 38

    override var pillCornerRadius: CGFloat { 7 }

    let event: CalendarEvent
    private let dayLabel: String
    private let timeText: String
    private let locationText: String?
    private let statusBadgeTitle: String?
    private let titleLabel: NSTextField
    private let timeLabel: NSTextField
    private let locationLabel: NSTextField?
    private let separatorTick: MenuColorBarView?
    private let calendarLabel: NSTextField?
    private let preferredSize: NSSize
    var onOpenEvent: ((CalendarEvent) -> Void)?

    override var intrinsicContentSize: NSSize { preferredSize }

    var titleTextColor: NSColor? { titleLabel.textColor }
    var displayedLocationText: String? { locationLabel?.stringValue }
    var titleLabelFrameInSelf: NSRect { convert(titleLabel.alignmentRect(forFrame: titleLabel.bounds), from: titleLabel) }
    var timeLabelFrameInSelf: NSRect { convert(timeLabel.alignmentRect(forFrame: timeLabel.bounds), from: timeLabel) }
    var locationLabelFrameInSelf: NSRect? { locationLabel.map { convert($0.alignmentRect(forFrame: $0.bounds), from: $0) } }
    var hasSeparatorTick: Bool { separatorTick != nil }
    var separatorTickFrameInSelf: CGRect? { separatorTick.map { convert($0.bounds, from: $0) } }
    var separatorTickColor: NSColor? { separatorTick?.color }
    var displayedCalendarTitle: String? { calendarLabel?.stringValue }

    init(
        event: CalendarEvent,
        dayLabel: String,
        timeText: String,
        locationText: String? = nil,
        namesCalendar: Bool,
        width: CGFloat,
        onOpenEvent: @escaping (CalendarEvent) -> Void
    ) {
        self.event = event
        self.dayLabel = dayLabel
        self.timeText = timeText
        self.locationText = locationText
        self.onOpenEvent = onOpenEvent
        self.statusBadgeTitle = switch event.participation {
        case .tentative: String(localized: "Tentative")
        case .pending: String(localized: "Pending")
        case .accepted, .unknown: nil
        }

        let label = NSTextField(labelWithString: event.title)
        label.font = .systemFont(ofSize: 12, weight: .regular)
        label.textColor = NSColor.labelColor.dynamicWithAlpha(0.88)
        label.lineBreakMode = .byTruncatingTail
        label.maximumNumberOfLines = 1
        label.cell?.truncatesLastVisibleLine = true
        label.setContentCompressionResistancePriority(.defaultHigh, for: .horizontal)
        label.setContentHuggingPriority(.defaultLow, for: .horizontal)
        label.translatesAutoresizingMaskIntoConstraints = false
        self.titleLabel = label

        let timeField = NSTextField(labelWithString: timeText)
        timeField.font = .monospacedDigitSystemFont(ofSize: 11, weight: .regular)
        timeField.textColor = .secondaryLabelColor
        timeField.alignment = .right
        timeField.lineBreakMode = .byClipping
        timeField.maximumNumberOfLines = 1
        timeField.setContentCompressionResistancePriority(.required, for: .horizontal)
        timeField.setContentHuggingPriority(.required, for: .horizontal)
        timeField.translatesAutoresizingMaskIntoConstraints = false
        self.timeLabel = timeField

        let contentWidth = width - Self.leadingInset - Self.barWidth - Self.barToContentGap - Self.trailingInset
        let timeWidth = max(31, ceil(timeField.intrinsicContentSize.width))
        let maxLocationWidth: CGFloat = width >= 310 ? 94 : 84
        // Reserve 21 pt for gaps (8 title->loc, 6 loc->tick, 1 tick, 6 tick->time) so Title >= 84 pt and Location >= 36 pt.
        let availableForTitleAndLoc = contentWidth - timeWidth - 21

        let showLocation = (locationText?.isEmpty == false) && availableForTitleAndLoc >= 120
        let locField: NSTextField?
        let tickView: MenuColorBarView?
        let locationCap: CGFloat
        if showLocation, let resolvedLocation = locationText {
            let field = NSTextField(labelWithString: resolvedLocation)
            field.font = .systemFont(ofSize: 11, weight: .regular)
            field.textColor = .tertiaryLabelColor
            field.alignment = .right
            field.lineBreakMode = .byTruncatingTail
            field.maximumNumberOfLines = 1
            field.cell?.truncatesLastVisibleLine = true
            field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            field.setContentHuggingPriority(.defaultHigh, for: .horizontal)
            field.translatesAutoresizingMaskIntoConstraints = false
            locField = field

            let tick = MenuColorBarView(color: NSColor.labelColor.dynamicWithAlpha(0.15))
            tick.translatesAutoresizingMaskIntoConstraints = false
            tickView = tick
            locationCap = min(maxLocationWidth, availableForTitleAndLoc - 84)
        } else {
            locField = nil
            tickView = nil
            locationCap = 0
        }
        self.locationLabel = locField
        self.separatorTick = tickView

        let showCalendarLine = namesCalendar && !event.calendarTitle.isEmpty
        let calLabel: NSTextField?
        if showCalendarLine {
            let field = NSTextField(labelWithString: event.calendarTitle)
            field.font = .systemFont(ofSize: 10.5, weight: .regular)
            field.textColor = .tertiaryLabelColor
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

        let height = showCalendarLine ? Self.withCalendarLineHeight : Self.singleLineHeight
        let preferredSize = NSSize(width: width, height: height)
        self.preferredSize = preferredSize
        super.init(frame: NSRect(origin: .zero, size: preferredSize))

        let isUnconfirmed = event.participation == .tentative || event.participation == .pending
        let barColor = (NSColor(cgColor: event.color) ?? .controlAccentColor)
            .dynamicWithAlpha(isUnconfirmed ? 0.35 : 0.68)
        let barView = MenuColorBarView(color: barColor)
        barView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(barView)

        let topRow = NSView()
        topRow.translatesAutoresizingMaskIntoConstraints = false
        topRow.addSubview(label)
        topRow.addSubview(timeField)

        var rowConstraints: [NSLayoutConstraint] = [
            label.topAnchor.constraint(equalTo: topRow.topAnchor),
            label.bottomAnchor.constraint(equalTo: topRow.bottomAnchor),
            label.leadingAnchor.constraint(equalTo: topRow.leadingAnchor),
            timeField.firstBaselineAnchor.constraint(equalTo: label.firstBaselineAnchor),
            timeField.trailingAnchor.constraint(equalTo: topRow.trailingAnchor),
            timeField.widthAnchor.constraint(greaterThanOrEqualToConstant: 31),
        ]

        if let locField, let tickView {
            topRow.addSubview(locField)
            topRow.addSubview(tickView)
            rowConstraints += [
                tickView.widthAnchor.constraint(equalToConstant: 1),
                tickView.heightAnchor.constraint(equalToConstant: 10),
                tickView.centerYAnchor.constraint(equalTo: label.centerYAnchor),
                tickView.trailingAnchor.constraint(equalTo: timeField.leadingAnchor, constant: -6),

                locField.firstBaselineAnchor.constraint(equalTo: label.firstBaselineAnchor),
                locField.trailingAnchor.constraint(equalTo: tickView.leadingAnchor, constant: -6),
                locField.widthAnchor.constraint(
                    greaterThanOrEqualToConstant: min(36, ceil(locField.intrinsicContentSize.width))
                ),
                locField.widthAnchor.constraint(lessThanOrEqualToConstant: locationCap),
                label.trailingAnchor.constraint(lessThanOrEqualTo: locField.leadingAnchor, constant: -8),
            ]
        } else {
            rowConstraints.append(
                label.trailingAnchor.constraint(lessThanOrEqualTo: timeField.leadingAnchor, constant: -8)
            )
        }
        NSLayoutConstraint.activate(rowConstraints)

        var constraints: [NSLayoutConstraint] = [
            barView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Self.leadingInset),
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
                barView.topAnchor.constraint(equalTo: topAnchor, constant: 6),
                barView.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -6),
                topRow.widthAnchor.constraint(equalTo: column.widthAnchor),
                column.leadingAnchor.constraint(equalTo: barView.trailingAnchor, constant: Self.barToContentGap),
                column.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -Self.trailingInset),
                column.centerYAnchor.constraint(equalTo: centerYAnchor),
            ]
        } else {
            addSubview(topRow)
            constraints += [
                barView.centerYAnchor.constraint(equalTo: centerYAnchor),
                barView.heightAnchor.constraint(equalToConstant: 14),
                topRow.leadingAnchor.constraint(equalTo: barView.trailingAnchor, constant: Self.barToContentGap),
                topRow.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -Self.trailingInset),
                topRow.centerYAnchor.constraint(equalTo: centerYAnchor),
            ]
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
        if let locationText, !locationText.isEmpty {
            parts.append(locationText)
        }
        if !event.calendarTitle.isEmpty,
           event.calendarTitle.localizedCaseInsensitiveCompare(event.title) != .orderedSame,
           locationText.map({ event.calendarTitle.localizedCaseInsensitiveCompare($0) != .orderedSame }) ?? true {
            parts.append(event.calendarTitle)
        }
        return parts.joined(separator: ", ")
    }

    override func accessibilityPerformPress() -> Bool {
        openEvent()
        return true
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
