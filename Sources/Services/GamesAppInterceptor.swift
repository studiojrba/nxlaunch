// Apple Games (com.apple.games) Home-button interception pattern adapted from
// vTanco/nxnative-console — https://github.com/vTanco/nxnative-console
// MIT License, Copyright (c) 2026 vTanco.
// The original MIT notice is preserved in Resources/LICENSES/nxnative-console-MIT.txt;
// this adaptation is distributed as part of nxLaunch under GPL-3.0.

import AppKit
import os

/// Makes the controller Home button bring up nxLaunch instead of Apple's Games app.
///
/// On macOS the controller Home button launches `com.apple.games`. While enabled, this service
/// observes workspace launches, force-terminates the Games app as soon as it appears, and routes
/// the press to nxLaunch: Quick-Return when a game is running, otherwise bring the launcher forward.
/// Decision logic lives in `handleLaunch(bundleIdentifier:terminate:)` so it is testable without
/// real `NSRunningApplication` instances.
@MainActor
final class GamesAppInterceptor {
    nonisolated static let gamesAppBundleIdentifier = "com.apple.games"
    /// Presses closer together than this are treated as one (duplicate launches, key repeat, re-entrancy).
    nonisolated static let defaultCooldown: TimeInterval = 1.0

    struct SessionState: Equatable {
        var isGameRunning: Bool
        var isLaunchPending: Bool
        var isReturnedMidGame: Bool

        static let idle = SessionState(isGameRunning: false, isLaunchPending: false, isReturnedMidGame: false)
    }

    enum Outcome: Equatable {
        /// Not the Games app, or interception is disabled.
        case ignored
        /// Games app was terminated, but a press was already handled within the cooldown window.
        case debounced
        /// Games app was terminated; a game launch is in flight so focus is left alone.
        case terminatedOnly
        /// Games app was terminated and Quick-Return was triggered for the running game.
        case quickReturn
        /// Games app was terminated and the launcher was brought forward.
        case broughtLauncherForward
    }

    private static let logger = Logger(subsystem: "com.nxnative.launch", category: "GamesAppInterceptor")

    var sessionState: () -> SessionState = { .idle }
    var onQuickReturn: () -> Void = {}
    var onBringLauncherForward: () -> Void = {}

    private(set) var isEnabled = false

    var isObserving: Bool {
        launchObserver != nil
    }

    private let notificationCenter: NotificationCenter
    private let cooldown: TimeInterval
    private let now: () -> Date
    private var launchObserver: NSObjectProtocol?
    private var lastHandledAt: Date?

    init(
        notificationCenter: NotificationCenter = NSWorkspace.shared.notificationCenter,
        cooldown: TimeInterval = GamesAppInterceptor.defaultCooldown,
        now: @escaping () -> Date = Date.init
    ) {
        self.notificationCenter = notificationCenter
        self.cooldown = cooldown
        self.now = now
    }

    deinit {
        if let launchObserver {
            notificationCenter.removeObserver(launchObserver)
        }
    }

    /// Starts or stops observing workspace launches. Idempotent.
    func setEnabled(_ enabled: Bool) {
        guard enabled != isEnabled else { return }
        isEnabled = enabled
        if enabled {
            startObserving()
        } else {
            stopObserving()
            lastHandledAt = nil
        }
    }

    /// Decides what to do with a launched application. `terminate` is only invoked for the Games app
    /// while enabled, and is invoked even inside the cooldown so no stray Games window survives.
    @discardableResult
    func handleLaunch(bundleIdentifier: String?, terminate: () -> Bool) -> Outcome {
        guard isEnabled, bundleIdentifier == Self.gamesAppBundleIdentifier else { return .ignored }

        if !terminate() {
            Self.logger.error("Could not terminate Apple Games after Home button press")
        }

        let timestamp = now()
        if let lastHandledAt, timestamp.timeIntervalSince(lastHandledAt) < cooldown {
            return .debounced
        }
        lastHandledAt = timestamp

        let state = sessionState()
        if state.isGameRunning {
            // Quick-Return toggles back into the game when already returned; Home must never do that.
            if state.isReturnedMidGame {
                onBringLauncherForward()
                return .broughtLauncherForward
            }
            onQuickReturn()
            return .quickReturn
        }
        if state.isLaunchPending {
            return .terminatedOnly
        }
        onBringLauncherForward()
        return .broughtLauncherForward
    }

    private func startObserving() {
        guard launchObserver == nil else { return }
        launchObserver = notificationCenter.addObserver(
            forName: NSWorkspace.didLaunchApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else {
                return
            }
            _ = MainActor.assumeIsolated {
                self?.handleLaunch(bundleIdentifier: app.bundleIdentifier) { app.forceTerminate() }
            }
        }
    }

    private func stopObserving() {
        guard let launchObserver else { return }
        notificationCenter.removeObserver(launchObserver)
        self.launchObserver = nil
    }
}
