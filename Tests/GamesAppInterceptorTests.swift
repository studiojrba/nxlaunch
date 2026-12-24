import AppKit
@testable import nxLaunchCore
import Testing

@MainActor
private final class InterceptorHarness {
    var clock = Date(timeIntervalSinceReferenceDate: 1000)
    var state = GamesAppInterceptor.SessionState.idle
    var quickReturns = 0
    var bringForwards = 0
    var terminations = 0
    let notificationCenter = NotificationCenter()
    let interceptor: GamesAppInterceptor

    init(cooldown: TimeInterval = 1.0) {
        var clockRef: (() -> Date)?
        interceptor = GamesAppInterceptor(
            notificationCenter: notificationCenter,
            cooldown: cooldown,
            now: { clockRef?() ?? .distantPast }
        )
        clockRef = { [unowned self] in clock }
        interceptor.sessionState = { [unowned self] in state }
        interceptor.onQuickReturn = { [unowned self] in quickReturns += 1 }
        interceptor.onBringLauncherForward = { [unowned self] in bringForwards += 1 }
    }

    @discardableResult
    func launch(_ bundleID: String? = GamesAppInterceptor.gamesAppBundleIdentifier) -> GamesAppInterceptor.Outcome {
        interceptor.handleLaunch(bundleIdentifier: bundleID) {
            terminations += 1
            return true
        }
    }
}

@Suite("GamesAppInterceptor")
@MainActor
struct GamesAppInterceptorTests {
    @Test("Only com.apple.games is intercepted")
    func bundleIdentifierFiltering() {
        let harness = InterceptorHarness()
        harness.interceptor.setEnabled(true)

        for other in ["com.apple.Safari", "com.apple.gamecenter", "com.apple.games.helper", "COM.APPLE.GAMES", ""] {
            #expect(harness.launch(other) == .ignored)
        }
        #expect(harness.launch(nil) == .ignored)
        #expect(harness.terminations == 0)
        #expect(harness.bringForwards == 0)

        #expect(harness.launch() == .broughtLauncherForward)
        #expect(harness.terminations == 1)
        #expect(harness.bringForwards == 1)
    }

    @Test("Disabled interceptor ignores Games launches and does not observe")
    func disabledToggle() {
        let harness = InterceptorHarness()
        #expect(harness.interceptor.isEnabled == false)
        #expect(harness.interceptor.isObserving == false)
        #expect(harness.launch() == .ignored)
        #expect(harness.terminations == 0)

        harness.interceptor.setEnabled(true)
        #expect(harness.interceptor.isObserving)
        harness.interceptor.setEnabled(true)
        #expect(harness.interceptor.isObserving)

        harness.interceptor.setEnabled(false)
        #expect(harness.interceptor.isObserving == false)
        #expect(harness.launch() == .ignored)
        #expect(harness.terminations == 0)
        #expect(harness.quickReturns == 0)
        #expect(harness.bringForwards == 0)
    }

    @Test("Repeated presses inside the cooldown terminate Games but route only once")
    func cooldownDebounce() {
        let harness = InterceptorHarness(cooldown: 1.0)
        harness.interceptor.setEnabled(true)

        #expect(harness.launch() == .broughtLauncherForward)
        harness.clock.addTimeInterval(0.4)
        #expect(harness.launch() == .debounced)
        harness.clock.addTimeInterval(0.5)
        #expect(harness.launch() == .debounced)
        #expect(harness.terminations == 3)
        #expect(harness.bringForwards == 1)

        harness.clock.addTimeInterval(0.2)
        #expect(harness.launch() == .broughtLauncherForward)
        #expect(harness.bringForwards == 2)
    }

    @Test("Re-enabling clears the cooldown window")
    func reenableClearsCooldown() {
        let harness = InterceptorHarness(cooldown: 10)
        harness.interceptor.setEnabled(true)
        #expect(harness.launch() == .broughtLauncherForward)
        harness.interceptor.setEnabled(false)
        harness.interceptor.setEnabled(true)
        #expect(harness.launch() == .broughtLauncherForward)
    }

    @Test("Idle launcher is brought forward")
    func idleBringsLauncherForward() {
        let harness = InterceptorHarness()
        harness.interceptor.setEnabled(true)
        #expect(harness.launch() == .broughtLauncherForward)
        #expect(harness.quickReturns == 0)
        #expect(harness.bringForwards == 1)
    }

    @Test("Running game triggers Quick-Return")
    func runningGameQuickReturns() {
        let harness = InterceptorHarness()
        harness.interceptor.setEnabled(true)
        harness.state = .init(isGameRunning: true, isLaunchPending: false, isReturnedMidGame: false)
        #expect(harness.launch() == .quickReturn)
        #expect(harness.quickReturns == 1)
        #expect(harness.bringForwards == 0)
    }

    @Test("Already returned mid-game only brings the launcher forward and never resumes the game")
    func alreadyReturnedMidGameDoesNotToggle() {
        let harness = InterceptorHarness()
        harness.interceptor.setEnabled(true)
        harness.state = .init(isGameRunning: true, isLaunchPending: false, isReturnedMidGame: true)
        #expect(harness.launch() == .broughtLauncherForward)
        #expect(harness.quickReturns == 0)
        #expect(harness.bringForwards == 1)
    }

    @Test("Pending game launch only closes Games and leaves focus alone")
    func pendingLaunchOnlyTerminates() {
        let harness = InterceptorHarness()
        harness.interceptor.setEnabled(true)
        harness.state = .init(isGameRunning: false, isLaunchPending: true, isReturnedMidGame: false)
        #expect(harness.launch() == .terminatedOnly)
        #expect(harness.terminations == 1)
        #expect(harness.quickReturns == 0)
        #expect(harness.bringForwards == 0)
    }

    @Test("Workspace notifications for other apps are ignored by the live observer")
    func liveObserverIgnoresOtherApps() {
        let harness = InterceptorHarness()
        harness.interceptor.setEnabled(true)
        harness.notificationCenter.post(
            name: NSWorkspace.didLaunchApplicationNotification,
            object: nil,
            userInfo: [NSWorkspace.applicationUserInfoKey: NSRunningApplication.current]
        )
        harness.notificationCenter.post(name: NSWorkspace.didLaunchApplicationNotification, object: nil)
        #expect(harness.bringForwards == 0)
        #expect(harness.quickReturns == 0)
    }
}

@Suite("HomeButtonTapTracker")
struct HomeButtonTapTrackerTests {
    private let start = Date(timeIntervalSinceReferenceDate: 0)

    @Test("Short press and release is a tap; long hold is not")
    func tapDuration() {
        var tracker = HomeButtonTapTracker()
        tracker.press(at: start)
        let shortTap = tracker.release(at: start.addingTimeInterval(0.2))
        #expect(shortTap)

        tracker.press(at: start)
        let longHold = tracker.release(at: start.addingTimeInterval(0.8))
        #expect(longHold == false)
    }

    @Test("Release without an observed press never fires (no bounce back into the game)")
    func releaseWithoutPress() {
        var tracker = HomeButtonTapTracker()
        let unpairedRelease = tracker.release(at: start)
        #expect(unpairedRelease == false)

        tracker.press(at: start)
        tracker.reset()
        let releaseAfterReset = tracker.release(at: start.addingTimeInterval(0.1))
        #expect(releaseAfterReset == false)
    }

    @Test("Repeated press events keep the first press time")
    func repeatedPressKeepsFirstTimestamp() {
        var tracker = HomeButtonTapTracker()
        tracker.press(at: start)
        tracker.press(at: start.addingTimeInterval(0.3))
        #expect(tracker.pressStartedAt == start)
        let release = tracker.release(at: start.addingTimeInterval(0.6))
        #expect(release == false)
    }
}
