import Foundation

/// The Moon's phase for the real current date (not the scrubbed simulated time), using the Moon's
/// age within the synodic month. Accurate to well within a day, plenty for a friendly "today's moon"
/// readout. Port of `kids/MoonPhase.kt`.
public struct MoonPhase: Sendable, Equatable {
    /// Raw values are the Android string names, which the translations are keyed by.
    public enum Name: String, Sendable {
        case new = "text_new_moon"
        case waxingCrescent = "text_waxing_crescent"
        case firstQuarter = "text_first_quarter"
        case waxingGibbous = "text_waxing_gibbous"
        case full = "text_full_moon"
        case waningGibbous = "text_waning_gibbous"
        case lastQuarter = "text_last_quarter"
        case waningCrescent = "text_waning_crescent"
    }

    public let emoji: String
    public let name: Name
    public let illuminationPercent: Int

    public init(nowMs: Int64) {
        let synodic = 29.530588853 // days between new moons
        let julianDate = Double(nowMs) / 86_400_000 + 2440587.5
        var age = (julianDate - 2451550.1).truncatingRemainder(dividingBy: synodic) // new moon of 2000-01-06
        if age < 0 { age += synodic }
        illuminationPercent = Int((1 - cos(2 * .pi * age / synodic)) / 2 * 100)
        (emoji, name) = switch age {
        case ..<1.85: ("🌑", .new)
        case ..<5.54: ("🌒", .waxingCrescent)
        case ..<9.23: ("🌓", .firstQuarter)
        case ..<12.91: ("🌔", .waxingGibbous)
        case ..<16.61: ("🌕", .full)
        case ..<20.30: ("🌖", .waningGibbous)
        case ..<23.99: ("🌗", .lastQuarter)
        case ..<27.68: ("🌘", .waningCrescent)
        default: ("🌑", .new)
        }
    }
}
