/// The top-most surface currently receiving controller / keyboard input, in priority order.
enum InputModal {
    case screensaver
    case launch
    case startupProfile
    case folderPicker
    case artwork
    case saves
    case profile
    case onboarding
    case settings
    case gameOptions
    case quitPrompt
    case launcherModal
    case launcher

    @MainActor
    static func resolve(_ d: InputRouterDelegate) -> InputModal {
        if d.screensaverView.isActive {
            return .screensaver
        }
        if d.isLaunchActive {
            return .launch
        }
        if d.isStartupProfileOpen, !d.isProfileOpen {
            return .startupProfile
        }
        if d.isFolderPickerOpen {
            return .folderPicker
        }
        if d.isArtworkOpen {
            return .artwork
        }
        if d.isSavesOpen {
            return .saves
        }
        if d.isProfileOpen {
            return .profile
        }
        if d.isOnboardingOpen {
            return .onboarding
        }
        if d.isSettingsOpen {
            return .settings
        }
        if d.isGameOptionsOpen {
            return .gameOptions
        }
        if d.isQuitPromptOpen {
            return .quitPrompt
        }
        if d.launcherView.isModalOpen {
            return .launcherModal
        }
        return .launcher
    }
}
