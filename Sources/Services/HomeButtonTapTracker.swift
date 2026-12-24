import Foundation

/// Detects a short Home-button tap for the background Quick-Return chord.
///
/// A release only counts as a tap when its press was observed by this tracker. Presses that began
/// before background-chord mode was entered (for example, Home pressed while the launcher was in
/// front, which launches Apple Games and resigns nxLaunch) are discarded by `reset()`, so their
/// release cannot toggle Quick-Return and bounce the player back into the game.
struct HomeButtonTapTracker {
    static let maxTapDuration: TimeInterval = 0.5

    private(set) var pressStartedAt: Date?

    mutating func press(at date: Date) {
        if pressStartedAt == nil {
            pressStartedAt = date
        }
    }

    /// Returns `true` when the release completes a tap that started with an observed press.
    mutating func release(at date: Date) -> Bool {
        guard let pressStartedAt else { return false }
        self.pressStartedAt = nil
        return date.timeIntervalSince(pressStartedAt) < Self.maxTapDuration
    }

    mutating func reset() {
        pressStartedAt = nil
    }
}
