import Foundation
import SwiftUI
import Testing
import UIKit
@testable import Boardly

/// Guards the color ramp against the regression that made cards vanish in dark mode:
/// the background and the card surface had drifted to the same near-black.
@MainActor
struct DesignTokenTests {
    private func hex(_ color: Color, _ style: UIUserInterfaceStyle) -> String {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(color)
            .resolvedColor(with: UITraitCollection(userInterfaceStyle: style))
            .getRed(&r, green: &g, blue: &b, alpha: &a)
        return String(format: "%02X%02X%02X", Int((r * 255).rounded()), Int((g * 255).rounded()), Int((b * 255).rounded()))
    }

    @Test func darkRampMatchesTheDesign() {
        #expect(hex(.boardlyBackground, .dark) == "121417")
        #expect(hex(.boardlyHeaderSurface, .dark) == "16181C")
        #expect(hex(.boardlySurface, .dark) == "1C1F24")
        #expect(hex(.boardlyCardBorder, .dark) == "262A30")
        #expect(hex(.boardlyInk, .dark) == "ECEAE4")
        // An unread row must stand out from the card it sits in.
        #expect(hex(.boardlyUnread, .dark) != hex(.boardlySurface, .dark))
    }

    @Test func lightRampMatchesTheDesign() {
        #expect(hex(.boardlyBackground, .light) == "F4F2EE")
        #expect(hex(.boardlySurface, .light) == "FFFFFF")
        #expect(hex(.boardlySeparator, .light) == "E8E5DF")
        #expect(hex(.boardlyInk, .light) == "1D1F24")
    }
}

struct DueStatusTests {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    /// 2026-06-15 12:00 UTC
    private let now = Date(timeIntervalSince1970: 1_781_524_800)

    private func status(hours: Double, isCompleted: Bool = false) -> DueStatus {
        DueStatus(due: now.addingTimeInterval(hours * 3600), isCompleted: isCompleted, now: now, calendar: calendar)
    }

    @Test func ranksDueDates() {
        #expect(status(hours: -1) == .overdue)
        #expect(status(hours: 3) == .today)
        #expect(status(hours: 24) == .upcoming)
        #expect(status(hours: -48, isCompleted: true) == .completed)
    }
}
