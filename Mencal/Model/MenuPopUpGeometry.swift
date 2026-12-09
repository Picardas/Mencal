import CoreGraphics

/// Screen-space geometry helpers for positioning the status menu:
/// - Corner-flip alignment under the status bar button (`origin(forAnchor:menuWidth:in:)`) matching
///   macOS menu bar panels (Wi-Fi, Battery): left-aligned when fitting rightward, right-aligned
///   when overflowing toward the trailing screen edge.
/// - Top-right fallback (`fallbackOrigin`) when the status button is unavailable or occluded.
nonisolated enum MenuPopUpGeometry {
    /// Fallback menu width used when the menu has not been laid out yet.
    static let fallbackMenuWidth: CGFloat = 300
    /// AppKit's horizontal safe-rect inset inside `screen.frame` for status-bar `NSMenu`s (`6 pt` on macOS 27).
    static let statusMenuEdgeInset: CGFloat = 6
    /// Native macOS 27 PullDown leading bleed (`5 pt`) applied by `NSPopupMenuWindow` before clamping.
    static let pullDownLeadingOffset: CGFloat = 5

    /// Button-local `positioningRect` for AppKit's PullDown status-menu path when overflowing:
    /// - Returns `nil` when the menu fits natively (`anchorRect.minX - 5 + menuWidth <= safeMaxX`
    ///   in LTR; mirrored in RTL).
    /// - Otherwise returns a translated `CGRect` in the status button's coordinate space so
    ///   AppKit's `parentBounds.minX - 5` places the menu's trailing edge at `anchorRect.maxX`.
    static func statusBarPositioningRect(
        forAnchor anchorRect: CGRect,
        anchorHeight: CGFloat,
        menuWidth: CGFloat,
        screenFrame: CGRect,
        isRightToLeft: Bool = false,
        edgeInset: CGFloat = statusMenuEdgeInset,
        pullDownLeadingOffset: CGFloat = pullDownLeadingOffset
    ) -> CGRect? {
        guard anchorHeight > 0, anchorHeight.isFinite,
              let safe = safeHorizontalBounds(
                  forAnchor: anchorRect,
                  menuWidth: menuWidth,
                  screenFrame: screenFrame,
                  edgeInset: edgeInset
              ),
              !fitsNatively(
                  anchorRect: anchorRect,
                  menuWidth: menuWidth,
                  safeMinX: safe.minX,
                  safeMaxX: safe.maxX,
                  isRightToLeft: isRightToLeft,
                  pullDownLeadingOffset: pullDownLeadingOffset
              )
        else { return nil }

        if isRightToLeft {
            let desiredMinX = min(safe.maxX - menuWidth, max(anchorRect.minX, safe.minX))
            let localX = (desiredMinX + menuWidth - anchorRect.width - pullDownLeadingOffset) - anchorRect.minX
            return CGRect(x: localX, y: 0, width: anchorRect.width, height: anchorHeight)
        } else {
            let desiredMinX = max(safe.minX, min(anchorRect.maxX, safe.maxX) - menuWidth)
            let localX = (desiredMinX + pullDownLeadingOffset) - anchorRect.minX
            return CGRect(x: localX, y: 0, width: anchorRect.width, height: anchorHeight)
        }
    }

    /// Confinement rect for `NSMenuDelegate.confinementRect(for:on:)`:
    /// - Returns `.zero` when the menu fits natively from `anchorRect`'s leading edge
    ///   (`anchorRect.minX - pullDownLeadingOffset + menuWidth <= safeMaxX` in LTR; mirrored in RTL),
    ///   letting AppKit align top-left natively.
    /// - Otherwise constrains the trailing edge to `anchorRect.maxX` (LTR) or leading edge to
    ///   `anchorRect.minX` (RTL) so AppKit clamps the menu flush to the status button's opposite
    ///   corner instead of the screen edge, while keeping `width >= menuWidth` (anti-shrink guard)
    ///   and preserving AppKit's full vertical bounds (`screenFrame.minY` / `height`).
    static func confinementRect(
        forAnchor anchorRect: CGRect,
        menuWidth: CGFloat,
        screenFrame: CGRect,
        isRightToLeft: Bool = false,
        edgeInset: CGFloat = statusMenuEdgeInset,
        pullDownLeadingOffset: CGFloat = pullDownLeadingOffset
    ) -> CGRect {
        guard let safe = safeHorizontalBounds(
            forAnchor: anchorRect,
            menuWidth: menuWidth,
            screenFrame: screenFrame,
            edgeInset: edgeInset
        ),
        !fitsNatively(
            anchorRect: anchorRect,
            menuWidth: menuWidth,
            safeMinX: safe.minX,
            safeMaxX: safe.maxX,
            isRightToLeft: isRightToLeft,
            pullDownLeadingOffset: pullDownLeadingOffset
        )
        else { return .zero }

        if isRightToLeft {
            let leftEdge = max(screenFrame.minX, min(anchorRect.minX, safe.maxX - menuWidth))
            let width = max(0, screenFrame.maxX - leftEdge)
            return CGRect(x: leftEdge, y: screenFrame.minY, width: width, height: screenFrame.height)
        } else {
            let rightEdge = min(screenFrame.maxX, max(anchorRect.maxX, safe.minX + menuWidth))
            let width = max(0, rightEdge - screenFrame.minX)
            return CGRect(x: screenFrame.minX, y: screenFrame.minY, width: width, height: screenFrame.height)
        }
    }

    private static func safeHorizontalBounds(
        forAnchor anchorRect: CGRect,
        menuWidth: CGFloat,
        screenFrame: CGRect,
        edgeInset: CGFloat
    ) -> (minX: CGFloat, maxX: CGFloat)? {
        guard !anchorRect.isNull, !anchorRect.isEmpty,
              !screenFrame.isNull, !screenFrame.isEmpty,
              anchorRect.width > 0, menuWidth > 0,
              anchorRect.minX.isFinite, anchorRect.maxX.isFinite,
              screenFrame.minX.isFinite, screenFrame.maxX.isFinite,
              menuWidth.isFinite
        else { return nil }

        let safeMinX = screenFrame.minX + edgeInset
        let safeMaxX = screenFrame.maxX - edgeInset
        guard safeMaxX > safeMinX else { return nil }
        return (safeMinX, safeMaxX)
    }

    private static func fitsNatively(
        anchorRect: CGRect,
        menuWidth: CGFloat,
        safeMinX: CGFloat,
        safeMaxX: CGFloat,
        isRightToLeft: Bool,
        pullDownLeadingOffset: CGFloat
    ) -> Bool {
        if isRightToLeft {
            return anchorRect.maxX + pullDownLeadingOffset - menuWidth >= safeMinX
        }
        return anchorRect.minX - pullDownLeadingOffset + menuWidth <= safeMaxX
    }

    /// Corner-aligned pop-up origin under `anchorRect` inside `visibleFrame`:
    /// - Left-aligned (`anchorRect.minX`) when `anchorRect.minX + menuWidth` fits within `margin`
    ///   of `visibleFrame.maxX`.
    /// - Right-aligned (`anchorRect.maxX - menuWidth`) otherwise, clamped inside `visibleFrame` only
    ///   when even the flipped edge would exceed the screen margin.
    static func origin(
        forAnchor anchorRect: CGRect,
        menuWidth: CGFloat,
        in visibleFrame: CGRect,
        margin: CGFloat = 8
    ) -> CGPoint {
        let width = max(menuWidth, 0)
        let minX = visibleFrame.minX + margin
        let maxRight = visibleFrame.maxX - margin
        let x: CGFloat
        if anchorRect.minX + width <= maxRight {
            x = max(minX, anchorRect.minX)
        } else {
            x = max(minX, min(anchorRect.maxX, maxRight) - width)
        }
        let y = min(anchorRect.minY, visibleFrame.maxY)
        return CGPoint(x: x, y: y)
    }

    /// Top-right pop-up origin inside `visibleFrame`, clamped so a menu of `menuWidth` stays
    /// within `margin` points of the leading edge.
    static func fallbackOrigin(
        in visibleFrame: CGRect,
        menuWidth: CGFloat,
        margin: CGFloat = 8
    ) -> CGPoint {
        let x = max(visibleFrame.minX + margin, visibleFrame.maxX - margin - max(menuWidth, 0))
        return CGPoint(x: x, y: visibleFrame.maxY)
    }

    /// Available vertical height below the status bar (or inside `visibleFrame` for a fallback
    /// pop-up) so height fitting never overestimates room in full-screen Spaces or with an
    /// auto-hidden menu bar where `visibleFrame.maxY == screenFrame.maxY`.
    static func availableMenuHeight(
        screenFrame: CGRect,
        visibleFrame: CGRect,
        anchorWindowMinY: CGFloat?,
        statusBarThickness: CGFloat,
        isOpeningFallbackPopUp: Bool
    ) -> CGFloat {
        guard !screenFrame.isNull, !screenFrame.isEmpty,
              !visibleFrame.isNull, !visibleFrame.isEmpty,
              screenFrame.minY.isFinite, screenFrame.maxY.isFinite,
              visibleFrame.minY.isFinite, visibleFrame.maxY.isFinite,
              visibleFrame.height.isFinite
        else { return 0 }

        if isOpeningFallbackPopUp {
            return max(0, visibleFrame.height)
        }

        let barThickness = statusBarThickness.isFinite ? max(statusBarThickness, 0) : 0
        var topY = min(visibleFrame.maxY, screenFrame.maxY - barThickness)
        if let anchorWindowMinY,
           anchorWindowMinY.isFinite,
           anchorWindowMinY > visibleFrame.minY,
           anchorWindowMinY <= screenFrame.maxY {
            topY = min(topY, anchorWindowMinY)
        }
        return max(0, topY - visibleFrame.minY)
    }
}
