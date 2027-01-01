import BoardlyKit

/// App-local preference (not a PLANKA setting): whether timers show anywhere in the
/// app, on the board views and in card detail. Hiding one never stops it or changes
/// the card on the server.
enum TimerVisibility {
    /// Kept from when the setting covered boards only, so earlier choices still apply.
    static let storageKey = "boardly.showsTimerOnBoards"
    static let defaultValue = true
}

extension Card {
    /// The stopwatch a board view should draw, or nil when hidden or never started.
    func visibleStopwatch(showsTimer: Bool) -> Stopwatch? {
        showsTimer ? stopwatchValue : nil
    }
}
