import CoreGraphics
import Testing
@testable import Mencal

@Suite struct MenuPopUpGeometryTests {
    @Test func fallbackMenuWidthIs300() {
        #expect(MenuPopUpGeometry.fallbackMenuWidth == 300)
    }

    @Test func fallbackOriginPlacesMenuAtTopRightWithMargin() {
        let visible = CGRect(x: 100, y: 50, width: 1200, height: 800)
        let origin = MenuPopUpGeometry.fallbackOrigin(
            in: visible,
            menuWidth: MenuPopUpGeometry.fallbackMenuWidth
        )
        #expect(origin == CGPoint(x: 1300 - 8 - 300, y: 850))
    }

    @Test func fallbackOriginClampsToLeadingMarginOnNarrowFrames() {
        let narrow = CGRect(x: 40, y: 20, width: 250, height: 600)
        let origin = MenuPopUpGeometry.fallbackOrigin(in: narrow, menuWidth: 300, margin: 8)
        #expect(origin == CGPoint(x: 48, y: 620))
    }

    @Test func fallbackOriginClampsNegativeMenuWidthToZero() {
        let visible = CGRect(x: 0, y: 25, width: 1440, height: 875)
        let origin = MenuPopUpGeometry.fallbackOrigin(in: visible, menuWidth: -50, margin: 12)
        #expect(origin == CGPoint(x: 1428, y: 900))
    }

    @Test func anchorOriginLeftAlignsWhenMenuFitsRightward() {
        let visible = CGRect(x: 0, y: 0, width: 1440, height: 875)
        let anchor = CGRect(x: 900, y: 875, width: 80, height: 24)
        for width in [CGFloat(294), CGFloat(316)] {
            let origin = MenuPopUpGeometry.origin(forAnchor: anchor, menuWidth: width, in: visible)
            #expect(origin == CGPoint(x: anchor.minX, y: anchor.minY))
        }
    }

    @Test func anchorOriginRightAlignsToButtonEdgeWhenOverflowingRightward() {
        let visible = CGRect(x: 0, y: 0, width: 1440, height: 875)
        let anchor = CGRect(x: 1260, y: 875, width: 80, height: 24) // maxX = 1340, screen maxX - 8 = 1432
        for width in [CGFloat(294), CGFloat(316)] {
            let origin = MenuPopUpGeometry.origin(forAnchor: anchor, menuWidth: width, in: visible)
            #expect(origin == CGPoint(x: anchor.maxX - width, y: anchor.minY))
            #expect(origin.x + width == anchor.maxX)
        }
    }

    @Test func anchorOriginFlipsAtExactMarginBoundary() {
        let visible = CGRect(x: 0, y: 0, width: 1440, height: 875)
        let width: CGFloat = 294
        // Just fits at margin 8: 1138 + 294 == 1432 -> left aligned.
        let fittingAnchor = CGRect(x: 1138, y: 875, width: 70, height: 24)
        #expect(MenuPopUpGeometry.origin(forAnchor: fittingAnchor, menuWidth: width, in: visible).x == 1138)

        // Overflows by 1 pt: 1139 + 294 == 1433 > 1432 -> right aligned to anchor.maxX (1209).
        let overflowingAnchor = CGRect(x: 1139, y: 875, width: 70, height: 24)
        let flipped = MenuPopUpGeometry.origin(forAnchor: overflowingAnchor, menuWidth: width, in: visible)
        #expect(flipped.x + width == overflowingAnchor.maxX)
    }

    @Test func anchorOriginClampsRightEdgeAndNarrowDisplays() {
        let visible = CGRect(x: 40, y: 0, width: 1400, height: 875) // maxX = 1440
        // Status button too close to screen edge so even anchor.maxX exceeds visible.maxX - 8.
        let farRightAnchor = CGRect(x: 1380, y: 880, width: 56, height: 24)
        let clampedRight = MenuPopUpGeometry.origin(forAnchor: farRightAnchor, menuWidth: 294, in: visible)
        #expect(clampedRight == CGPoint(x: visible.maxX - 8 - 294, y: visible.maxY))

        let tinyVisible = CGRect(x: 40, y: 0, width: 200, height: 600)
        let tinyOrigin = MenuPopUpGeometry.origin(forAnchor: farRightAnchor, menuWidth: 294, in: tinyVisible)
        #expect(tinyOrigin == CGPoint(x: tinyVisible.minX + 8, y: tinyVisible.maxY))
    }

    @Test func confinementRectReturnsZeroWhenMenuFitsRightward() {
        let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let anchor = CGRect(x: 900, y: 875, width: 80, height: 24)
        for width in [CGFloat(294), CGFloat(316)] {
            #expect(MenuPopUpGeometry.confinementRect(
                forAnchor: anchor,
                menuWidth: width,
                screenFrame: screen
            ) == .zero)
        }
    }

    @Test func confinementRectRightAlignsToButtonEdgeWhenOverflowingRightward() {
        let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let anchor = CGRect(x: 1260, y: 875, width: 80, height: 24) // maxX = 1340, safeMaxX = 1434
        for width in [CGFloat(294), CGFloat(316)] {
            let rect = MenuPopUpGeometry.confinementRect(
                forAnchor: anchor,
                menuWidth: width,
                screenFrame: screen
            )
            #expect(rect == CGRect(x: screen.minX, y: screen.minY, width: anchor.maxX - screen.minX, height: screen.height))
            #expect(rect.maxX == anchor.maxX)
        }
    }

    @Test func confinementRectFlipsAtExactSixPointEdgeInsetBoundary() {
        let screen = CGRect(x: 0, y: 0, width: 1440, height: 900) // safeMaxX = 1434
        let width: CGFloat = 294
        // 1145 - 5 (pullDownLeadingOffset) + 294 == 1434 -> fits natively -> .zero
        let exactFit = CGRect(x: 1145, y: 875, width: 70, height: 24)
        #expect(MenuPopUpGeometry.confinementRect(forAnchor: exactFit, menuWidth: width, screenFrame: screen) == .zero)

        // 1146 - 5 + 294 == 1435 > 1434 -> flips right edge to anchor.maxX (1216)
        let overflow = CGRect(x: 1146, y: 875, width: 70, height: 24)
        let rect = MenuPopUpGeometry.confinementRect(forAnchor: overflow, menuWidth: width, screenFrame: screen)
        #expect(rect.maxX == overflow.maxX)
    }

    @Test func confinementRectGuardsAgainstMenuShrinkingAndSupportsMultiMonitorAndRTL() {
        // Anti-shrink guard: anchor.maxX - screen.minX < 6 + width keeps width >= safeMinX + width.
        let narrow = CGRect(x: 0, y: 0, width: 320, height: 600)
        let tightAnchor = CGRect(x: 100, y: 575, width: 40, height: 24) // maxX = 140 < 6 + 294 = 300
        let guarded = MenuPopUpGeometry.confinementRect(forAnchor: tightAnchor, menuWidth: 294, screenFrame: narrow)
        #expect(guarded.width == 300)

        // Multi-monitor negative coordinates (display left of primary)
        let leftScreen = CGRect(x: -1920, y: 0, width: 1920, height: 1080)
        let leftOverflowAnchor = CGRect(x: -180, y: 1055, width: 70, height: 24)
        let leftRect = MenuPopUpGeometry.confinementRect(
            forAnchor: leftOverflowAnchor,
            menuWidth: 294,
            screenFrame: leftScreen
        )
        #expect(leftRect == CGRect(x: -1920, y: 0, width: -110 - (-1920), height: 1080))
        #expect(leftRect.maxX == leftOverflowAnchor.maxX)

        // RTL mirroring
        let rtlScreen = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let rtlOverflowLeft = CGRect(x: 120, y: 875, width: 70, height: 24) // maxX = 190, 190 - 294 < 6 -> flip to minX
        let rtlRect = MenuPopUpGeometry.confinementRect(
            forAnchor: rtlOverflowLeft,
            menuWidth: 294,
            screenFrame: rtlScreen,
            isRightToLeft: true
        )
        #expect(rtlRect.minX == rtlOverflowLeft.minX)
        #expect(rtlRect.maxX == rtlScreen.maxX)

        // Degenerate anchor or zero width returns .zero
        #expect(MenuPopUpGeometry.confinementRect(forAnchor: .zero, menuWidth: 294, screenFrame: rtlScreen) == .zero)
        #expect(MenuPopUpGeometry.confinementRect(forAnchor: tightAnchor, menuWidth: 0, screenFrame: rtlScreen) == .zero)
    }

    @Test func statusBarPositioningRectReturnsNilWhenFittingAndFlipsWhenOverflowing() throws {
        let screen = CGRect(x: 0, y: 0, width: 1470, height: 956) // safeMaxX = 1464
        let menuWidth: CGFloat = 294

        // Fits natively: 1000 - 5 + 294 = 1289 <= 1464 -> nil.
        let fittingAnchor = CGRect(x: 1000, y: 928.5, width: 82, height: 22)
        #expect(MenuPopUpGeometry.statusBarPositioningRect(
            forAnchor: fittingAnchor,
            anchorHeight: 33,
            menuWidth: menuWidth,
            screenFrame: screen
        ) == nil)

        // Exact boundary: 1175 - 5 + 294 == 1464 -> fits natively -> nil.
        let exactFit = CGRect(x: 1175, y: 928.5, width: 82, height: 22)
        #expect(MenuPopUpGeometry.statusBarPositioningRect(
            forAnchor: exactFit,
            anchorHeight: 33,
            menuWidth: menuWidth,
            screenFrame: screen
        ) == nil)

        // Overflowing right: 1199 - 5 + 294 = 1488 > 1464 -> flips trailing edge to anchor.maxX (1281).
        let overflowAnchor = CGRect(x: 1199, y: 928.5, width: 82, height: 22)
        let rect = try #require(MenuPopUpGeometry.statusBarPositioningRect(
            forAnchor: overflowAnchor,
            anchorHeight: 33,
            menuWidth: menuWidth,
            screenFrame: screen
        ))
        let resolvedMinX = (overflowAnchor.minX + rect.minX) - 5
        #expect(resolvedMinX + menuWidth == overflowAnchor.maxX)
        #expect(rect.height == 33)
        #expect(rect.width == overflowAnchor.width)

        // Too far right so even anchor.maxX > safeMaxX clamps cleanly inside safeMaxX.
        let farRight = CGRect(x: 1400, y: 928.5, width: 68, height: 22)
        let clamped = try #require(MenuPopUpGeometry.statusBarPositioningRect(
            forAnchor: farRight,
            anchorHeight: 33,
            menuWidth: menuWidth,
            screenFrame: screen
        ))
        #expect((farRight.minX + clamped.minX) - 5 + menuWidth == screen.maxX - 6)

        // Multi-monitor negative coordinates + RTL + degenerate inputs.
        let leftScreen = CGRect(x: -1920, y: 0, width: 1920, height: 1080)
        let leftOverflow = CGRect(x: -180, y: 1055, width: 82, height: 22)
        let leftRect = try #require(MenuPopUpGeometry.statusBarPositioningRect(
            forAnchor: leftOverflow,
            anchorHeight: 33,
            menuWidth: menuWidth,
            screenFrame: leftScreen
        ))
        #expect((leftOverflow.minX + leftRect.minX) - 5 + menuWidth == leftOverflow.maxX)

        let rtlOverflow = CGRect(x: 120, y: 928.5, width: 82, height: 22)
        let rtlRect = try #require(MenuPopUpGeometry.statusBarPositioningRect(
            forAnchor: rtlOverflow,
            anchorHeight: 33,
            menuWidth: menuWidth,
            screenFrame: screen,
            isRightToLeft: true
        ))
        let rtlResolvedMinX = (rtlOverflow.minX + rtlRect.maxX) + 5 - menuWidth
        #expect(rtlResolvedMinX == rtlOverflow.minX)

        #expect(MenuPopUpGeometry.statusBarPositioningRect(
            forAnchor: .zero, anchorHeight: 33, menuWidth: menuWidth, screenFrame: screen
        ) == nil)
        #expect(MenuPopUpGeometry.statusBarPositioningRect(
            forAnchor: overflowAnchor, anchorHeight: 0, menuWidth: menuWidth, screenFrame: screen
        ) == nil)
    }

    @Test func confinementRectAndPositioningRectAgreeAcrossBoundaryAndNegativeXScreens() throws {
        let menuWidth: CGFloat = 294
        let anchorHeight: CGFloat = 33
        let pullDownOffset = MenuPopUpGeometry.pullDownLeadingOffset
        let edgeInset = MenuPopUpGeometry.statusMenuEdgeInset

        let screens = [
            CGRect(x: 0, y: 0, width: 1470, height: 956),
            CGRect(x: -1920, y: 0, width: 1920, height: 1080),
            CGRect(x: -2560, y: -360, width: 2560, height: 1440),
        ]

        for screen in screens {
            let safeMinX = screen.minX + edgeInset
            let safeMaxX = screen.maxX - edgeInset
            let anchorY = screen.maxY - 27

            // LTR exact boundary fit: both helpers defer to AppKit's native left alignment.
            let ltrExactFit = CGRect(x: safeMaxX + pullDownOffset - menuWidth, y: anchorY, width: 82, height: 22)
            #expect(MenuPopUpGeometry.confinementRect(forAnchor: ltrExactFit, menuWidth: menuWidth, screenFrame: screen) == .zero)
            #expect(MenuPopUpGeometry.statusBarPositioningRect(
                forAnchor: ltrExactFit, anchorHeight: anchorHeight, menuWidth: menuWidth, screenFrame: screen
            ) == nil)

            // LTR 1 pt overflow: both align trailing edge to anchor.maxX.
            let ltrOverflow = CGRect(x: ltrExactFit.minX + 1, y: anchorY, width: 82, height: 22)
            let ltrConfinement = MenuPopUpGeometry.confinementRect(forAnchor: ltrOverflow, menuWidth: menuWidth, screenFrame: screen)
            let ltrPos = try #require(MenuPopUpGeometry.statusBarPositioningRect(
                forAnchor: ltrOverflow, anchorHeight: anchorHeight, menuWidth: menuWidth, screenFrame: screen
            ))
            #expect(ltrConfinement.minX == screen.minX)
            #expect(ltrConfinement.minY == screen.minY)
            #expect(ltrConfinement.height == screen.height)
            #expect(ltrConfinement.maxX == ltrOverflow.maxX)
            #expect((ltrOverflow.minX + ltrPos.minX) - pullDownOffset + menuWidth == ltrOverflow.maxX)

            // LTR far-right clamp: positioningRect clamps within safeMaxX and confinement stays within screenFrame.
            let ltrFarRight = CGRect(x: screen.maxX - 60, y: anchorY, width: 56, height: 22)
            let farConfinement = MenuPopUpGeometry.confinementRect(forAnchor: ltrFarRight, menuWidth: menuWidth, screenFrame: screen)
            let farPos = try #require(MenuPopUpGeometry.statusBarPositioningRect(
                forAnchor: ltrFarRight, anchorHeight: anchorHeight, menuWidth: menuWidth, screenFrame: screen
            ))
            #expect(farConfinement.maxX == ltrFarRight.maxX)
            #expect((ltrFarRight.minX + farPos.minX) - pullDownOffset + menuWidth == safeMaxX)

            // RTL exact boundary fit: both helpers defer to AppKit's native right alignment.
            let rtlExactFit = CGRect(x: safeMinX - pullDownOffset + menuWidth - 82, y: anchorY, width: 82, height: 22)
            #expect(MenuPopUpGeometry.confinementRect(
                forAnchor: rtlExactFit, menuWidth: menuWidth, screenFrame: screen, isRightToLeft: true
            ) == .zero)
            #expect(MenuPopUpGeometry.statusBarPositioningRect(
                forAnchor: rtlExactFit, anchorHeight: anchorHeight, menuWidth: menuWidth, screenFrame: screen, isRightToLeft: true
            ) == nil)

            // RTL 1 pt overflow: both align leading edge to anchor.minX.
            let rtlOverflow = CGRect(x: rtlExactFit.minX - 1, y: anchorY, width: 82, height: 22)
            let rtlConfinement = MenuPopUpGeometry.confinementRect(
                forAnchor: rtlOverflow, menuWidth: menuWidth, screenFrame: screen, isRightToLeft: true
            )
            let rtlPos = try #require(MenuPopUpGeometry.statusBarPositioningRect(
                forAnchor: rtlOverflow, anchorHeight: anchorHeight, menuWidth: menuWidth, screenFrame: screen, isRightToLeft: true
            ))
            #expect(rtlConfinement.minX == rtlOverflow.minX)
            #expect(rtlConfinement.maxX == screen.maxX)
            #expect((rtlOverflow.minX + rtlPos.maxX) + pullDownOffset - menuWidth == rtlOverflow.minX)
        }
    }

    @Test func availableMenuHeightAccountsForFullScreenHiddenBarDockAndFallback() {
        // Normal desktop on a 14" notched MacBook Pro: visibleFrame excludes the 33 pt bar.
        let laptopFrame = CGRect(x: 0, y: 0, width: 1470, height: 956)
        let laptopDesktopVisible = CGRect(x: 0, y: 0, width: 1470, height: 923)
        #expect(MenuPopUpGeometry.availableMenuHeight(
            screenFrame: laptopFrame,
            visibleFrame: laptopDesktopVisible,
            anchorWindowMinY: 923,
            statusBarThickness: 22,
            isOpeningFallbackPopUp: false
        ) == 923)

        // Full-Screen Space or auto-hidden menu bar: visibleFrame equals full frame, yet the
        // revealed status bar anchors the menu at y = 923 -> available height is 923, not 956.
        #expect(MenuPopUpGeometry.availableMenuHeight(
            screenFrame: laptopFrame,
            visibleFrame: laptopFrame,
            anchorWindowMinY: 923,
            statusBarThickness: 22,
            isOpeningFallbackPopUp: false
        ) == 923)

        // Full-Screen Space when anchorWindowMinY is nil or degenerate (0): falls back to bar thickness.
        #expect(MenuPopUpGeometry.availableMenuHeight(
            screenFrame: laptopFrame,
            visibleFrame: laptopFrame,
            anchorWindowMinY: nil,
            statusBarThickness: 22,
            isOpeningFallbackPopUp: false
        ) == 934)
        #expect(MenuPopUpGeometry.availableMenuHeight(
            screenFrame: laptopFrame,
            visibleFrame: laptopFrame,
            anchorWindowMinY: 0,
            statusBarThickness: 22,
            isOpeningFallbackPopUp: false
        ) == 934)

        // Visible bottom Dock (70 pt): subtracts Dock from bottom as well.
        let dockedVisible = CGRect(x: 0, y: 70, width: 1470, height: 853)
        #expect(MenuPopUpGeometry.availableMenuHeight(
            screenFrame: laptopFrame,
            visibleFrame: dockedVisible,
            anchorWindowMinY: 923,
            statusBarThickness: 22,
            isOpeningFallbackPopUp: false
        ) == 853)

        // Multi-display negative-Y coordinates.
        let lowerFrame = CGRect(x: 0, y: -1080, width: 1920, height: 1080)
        let lowerVisible = CGRect(x: 0, y: -1020, width: 1920, height: 1020)
        #expect(MenuPopUpGeometry.availableMenuHeight(
            screenFrame: lowerFrame,
            visibleFrame: lowerVisible,
            anchorWindowMinY: -24,
            statusBarThickness: 22,
            isOpeningFallbackPopUp: false
        ) == 996)

        // Fallback popup uses visibleFrame.height even when an anchor minY is passed.
        #expect(MenuPopUpGeometry.availableMenuHeight(
            screenFrame: laptopFrame,
            visibleFrame: dockedVisible,
            anchorWindowMinY: 923,
            statusBarThickness: 22,
            isOpeningFallbackPopUp: true
        ) == 853)

        // Degenerate rects return 0.
        #expect(MenuPopUpGeometry.availableMenuHeight(
            screenFrame: .null,
            visibleFrame: laptopFrame,
            anchorWindowMinY: 923,
            statusBarThickness: 22,
            isOpeningFallbackPopUp: false
        ) == 0)
    }
}
