import BoardlyKit

/// App-local preference (not a PLANKA setting): whether cards show their timer on the
/// board's kanban, list and grid views. Card detail always keeps it, since that is
/// where the timer is started and stopped.
enum TimerVisibility {
    static let storageKey = "boardly.showsTimerOnBoards"
    static let defaultValue = true
}

extension Card {
    /// The stopwatch a board view should draw, or nil when hidden or never started.
    func boardStopwatch(showsTimer: Bool) -> Stopwatch? {
        showsTimer ? stopwatchValue : nil
    }
}
