import AppKit
import QuartzCore

/// Constructs the main application menu, `LauncherWindow`, and root view hierarchy.
@MainActor
enum AppWindowBuilder {
    struct Views {
        let window: LauncherWindow
        let launcherView: LauncherView
        let settingsView: SettingsView
        let gameOptionsView: GameOptionsView
        let onboardingView: OnboardingView
        let folderPickerView: FolderPickerView
        let profileModalView: ProfileModalView
        let profileStartupView: ProfileStartupView
        let savesModalView: GameSavesModalView
        let artworkEditorView: GameArtworkEditorView
        let screensaverView: ScreensaverView
    }

    struct Hooks {
        let canStartIdleScreensaver: () -> Bool
        let onIdleTimeout: () -> Void
        let onDismissScreensaver: () -> Void
        let onLaunchFromScreensaver: (GameEntry) -> Void
    }

    static func setupMenu(target: AnyObject, settingsAction: Selector) {
        let mainMenu = NSMenu()
        let appItem = NSMenuItem()
        mainMenu.addItem(appItem)
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "Settings…", action: settingsAction, keyEquivalent: ",")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Quit nxLaunch", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        NSApp.mainMenu = mainMenu
    }

    static func buildWindowAndViews(
        config: LauncherConfig,
        windowPresentation: WindowPresentationCoordinator,
        idleCoordinator: IdleScreensaverCoordinator,
        hooks: Hooks
    ) -> Views {
        let initialFrame = config.fullscreen
            ? (NSScreen.main?.frame ?? NSRect(x: 0, y: 0, width: 1280, height: 720))
            : windowPresentation.defaultWindowedFrame(on: NSScreen.main)
        let styleMask: NSWindow.StyleMask = config.fullscreen
            ? [.borderless]
            : [.titled, .closable, .miniaturizable, .resizable]
        let window = LauncherWindow(
            contentRect: initialFrame, styleMask: styleMask, backing: .buffered, defer: false
        )
        window.title = "nxLaunch"
        window.appearance = NSAppearance(named: .darkAqua)
        window.titlebarAppearsTransparent = true
        window.minSize = NSSize(width: 800, height: 540)
        window.level = .normal
        window.backgroundColor = NSColor(srgbRed: 0.055, green: 0.055, blue: 0.063, alpha: 1.0)

        let launcherView = LauncherView(frame: NSRect(origin: .zero, size: initialFrame.size))
        launcherView.autoresizingMask = [.width, .height]
        launcherView.alphaValue = 0
        launcherView.setBackgroundStyle(config.backgroundStyle, animated: false)
        launcherView.setBatteryDisplayMode(config.batteryDisplayMode)

        let settingsView = SettingsView(frame: launcherView.bounds)
        settingsView.autoresizingMask = [.width, .height]
        launcherView.addSubview(settingsView)

        let gameOptionsView = GameOptionsView(frame: launcherView.bounds)
        gameOptionsView.autoresizingMask = [.width, .height]
        launcherView.addSubview(gameOptionsView)

        let onboardingView = OnboardingView(frame: launcherView.bounds)
        onboardingView.autoresizingMask = [.width, .height]
        launcherView.addSubview(onboardingView)

        let profileStartupView = ProfileStartupView(frame: launcherView.bounds)
        profileStartupView.autoresizingMask = [.width, .height]
        launcherView.addSubview(profileStartupView)

        let profileModalView = ProfileModalView(frame: launcherView.bounds)
        profileModalView.autoresizingMask = [.width, .height]
        launcherView.addSubview(profileModalView)

        let savesModalView = GameSavesModalView(frame: launcherView.bounds)
        savesModalView.autoresizingMask = [.width, .height]
        launcherView.addSubview(savesModalView)

        let artworkEditorView = GameArtworkEditorView(frame: launcherView.bounds)
        artworkEditorView.autoresizingMask = [.width, .height]
        launcherView.addSubview(artworkEditorView)

        let folderPickerView = FolderPickerView(frame: launcherView.bounds)
        folderPickerView.autoresizingMask = [.width, .height]
        launcherView.addSubview(folderPickerView)

        launcherView.setModalTopAnchor(folderPickerView)
        launcherView.setModalOverlays([
            settingsView,
            gameOptionsView,
            onboardingView,
            profileStartupView,
            profileModalView,
            savesModalView,
            artworkEditorView,
            folderPickerView,
        ])

        let screensaverView = ScreensaverView(frame: launcherView.bounds)
        screensaverView.autoresizingMask = [.width, .height]
        screensaverView.onDismiss = hooks.onDismissScreensaver
        screensaverView.onLaunchGame = hooks.onLaunchFromScreensaver
        launcherView.addSubview(screensaverView)

        idleCoordinator.canStartIdleScreensaver = hooks.canStartIdleScreensaver
        idleCoordinator.onIdleTimeout = hooks.onIdleTimeout
        idleCoordinator.installActivityMonitor()
        idleCoordinator.startIdleTimer(timeoutSeconds: config.screensaverTimeout.seconds)

        window.contentView = launcherView
        window.setFrame(initialFrame, display: true)
        window.makeKeyAndOrderFront(nil)
        if config.fullscreen {
            NSApp.presentationOptions = [.hideDock, .hideMenuBar]
            CursorActivity.hideUntilMouseMoves()
        } else {
            NSApp.presentationOptions = []
        }
        NSApp.activate()

        return Views(
            window: window,
            launcherView: launcherView,
            settingsView: settingsView,
            gameOptionsView: gameOptionsView,
            onboardingView: onboardingView,
            folderPickerView: folderPickerView,
            profileModalView: profileModalView,
            profileStartupView: profileStartupView,
            savesModalView: savesModalView,
            artworkEditorView: artworkEditorView,
            screensaverView: screensaverView
        )
    }
}
