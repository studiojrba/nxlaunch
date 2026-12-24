import AppKit
import QuartzCore

/// Controller-navigable modal overlay for configuring launcher preferences.
final class SettingsView: NSView {
    enum Tab: Int, CaseIterable {
        case library
        case saves
        case video
        case appearance
        case controllers
    }

    enum Row: Int, CaseIterable {
        case gamesDir
        case onlyNxnative
        case onlineMetadata
        case rescanLibrary
        case steamGridDBKey
        case showStartupProfilePicker
        case backgroundStyle
        case heroBackdrop
        case screensaverTimeout
        case screensaverStyle
        case keepScreenAwake
        case hapticsEnabled
        case showBatteryPercentage
        case returnChordMode
        case pauseGameInBackground
        case interceptHomeButton

        var tab: Tab {
            switch self {
            case .gamesDir, .onlyNxnative, .onlineMetadata, .rescanLibrary, .steamGridDBKey, .showStartupProfilePicker:
                .library
            case .backgroundStyle, .heroBackdrop, .screensaverTimeout, .screensaverStyle, .keepScreenAwake:
                .appearance
            case .hapticsEnabled, .showBatteryPercentage, .returnChordMode, .pauseGameInBackground,
                 .interceptHomeButton:
                .controllers
            }
        }
    }

    var onConfigChanged: ((LauncherConfig, Bool) -> Void)?
    var onChooseCustomFolder: (() -> Void)?
    var onChooseBackupFolder: (() -> Void)?
    var onRevealInFinder: ((URL) -> Void)?
    var onToast: ((_ message: String, _ symbol: String) -> Void)?
    var onRescanLibrary: (() -> Void)?
    var onPreviewScreensaver: (() -> Void)?
    var onClose: (() -> Void)?

    private let modalShell = ModalCardOverlayView(scrimAlpha: 0.70, dismissOnBackdropClick: true)

    private var card: NSView {
        modalShell.card
    }

    private let titleLabel = NSTextField(labelWithString: "nxLaunch Settings")
    private let closeButton = ModalCloseButton(accessibilityDescription: "Close Settings")
    private let scrollView = NSScrollView()
    private let scrollContent = FlippedView()
    private let libraryStack = SettingsView.makeTabStack()
    private let appearanceStack = SettingsView.makeTabStack()
    private let controllersStack = SettingsView.makeTabStack()
    private let hintsStack = NSStackView()
    private let tabBar = NSStackView()
    private let libraryTabButton = TabButtonView(title: "Library", minWidth: 120)
    private let savesTabButton = TabButtonView(title: "Save Data", minWidth: 126)
    private let videoTabButton = TabButtonView(title: "Display & Audio", minWidth: 152)
    private let appearanceTabButton = TabButtonView(title: "Appearance", minWidth: 128)
    private let controllersTabButton = TabButtonView(title: "Controls", minWidth: 120)
    private let confirmView = DisplayConfirmView()
    let saveDataTabView = SaveDataTabView()
    let videoOptionsView = VideoOptionsView()
    private(set) var activeTab: Tab = .library

    private var rowViews: [SettingsRowView] = []
    private var sectionHeaders: [ModalSectionHeaderLabel] = []
    private var currentScale: CGFloat = 1.0
    private var preferredCardWidthConstraint: NSLayoutConstraint?
    private var maxCardWidthConstraint: NSLayoutConstraint?
    private var maxCardHeightConstraint: NSLayoutConstraint?
    private var titleTopConstraint: NSLayoutConstraint?
    private var closeTrailingConstraint: NSLayoutConstraint?
    private var tabBarTopConstraint: NSLayoutConstraint?
    private var scrollTopConstraint: NSLayoutConstraint?
    private var scrollLeadingConstraint: NSLayoutConstraint?
    private var scrollTrailingConstraint: NSLayoutConstraint?
    private var hintsTopConstraint: NSLayoutConstraint?
    private var hintsBottomConstraint: NSLayoutConstraint?
    private var selectedRow = 0
    private var mouseGuard = MouseJitterGuard()
    var isBackupFolderRowSelected: Bool {
        activeTab == .saves && saveDataTabView.isBackupFolderRowSelected
    }

    private var lastCustomGamesDir: String?
    private let steamGridDBKeyManager = SteamGridDBKeyManager()
    private var hasSteamGridDBKey = false
    private var steamGridDBKeyStatusText = "Not Set"
    private var config = LauncherConfig.defaultConfig
    private var lastControllerStatus: ControllerStatus?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setup()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setup() {
        isHidden = true

        modalShell.canDismissOnBackdropClick = { [weak self] in
            self?.confirmView.isActive == false
        }
        modalShell.onBackdropClick = { [weak self] in
            self?.onClose?()
        }
        modalShell.install(in: self)

        titleLabel.font = .systemFont(ofSize: 28, weight: .semibold)
        titleLabel.textColor = .white
        titleLabel.alignment = .center
        titleLabel.translatesAutoresizingMaskIntoConstraints = false

        closeButton.onClose = { [weak self] in
            self?.handleCloseButton()
        }

        hintsStack.orientation = .horizontal
        hintsStack.spacing = 20
        hintsStack.alignment = .centerY
        hintsStack.translatesAutoresizingMaskIntoConstraints = false

        let clipView = FlippedClipView()
        clipView.drawsBackground = false
        scrollView.contentView = clipView
        scrollView.wantsLayer = true
        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder
        scrollView.hasVerticalScroller = false
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.scrollerStyle = .overlay
        scrollView.setContentCompressionResistancePriority(.defaultLow, for: .vertical)
        scrollView.translatesAutoresizingMaskIntoConstraints = false

        scrollContent.wantsLayer = true
        scrollContent.translatesAutoresizingMaskIntoConstraints = false
        scrollView.documentView = scrollContent

        card.addSubview(titleLabel)
        card.addSubview(closeButton)
        card.addSubview(scrollView)
        card.addSubview(hintsStack)

        scrollContent.addSubview(libraryStack)
        scrollContent.addSubview(appearanceStack)
        scrollContent.addSubview(controllersStack)

        setupTabBar()
        setupSaveDataTab()
        setupVideoOptions()
        buildSectionRows()
        activateLayoutConstraints()

        confirmView.frame = bounds
        confirmView.autoresizingMask = [.width, .height]
        addSubview(confirmView)
        applyTab(.library)
    }

    private func setupTabBar() {
        tabBar.orientation = .horizontal
        tabBar.spacing = 10
        tabBar.alignment = .centerY
        tabBar.translatesAutoresizingMaskIntoConstraints = false
        tabBar.addArrangedSubview(libraryTabButton)
        tabBar.addArrangedSubview(savesTabButton)
        tabBar.addArrangedSubview(videoTabButton)
        tabBar.addArrangedSubview(appearanceTabButton)
        tabBar.addArrangedSubview(controllersTabButton)
        libraryTabButton.onClick = { [weak self] in self?.selectTab(.library) }
        savesTabButton.onClick = { [weak self] in self?.selectTab(.saves) }
        videoTabButton.onClick = { [weak self] in self?.selectTab(.video) }
        appearanceTabButton.onClick = { [weak self] in self?.selectTab(.appearance) }
        controllersTabButton.onClick = { [weak self] in self?.selectTab(.controllers) }
        card.addSubview(tabBar)
    }

    private func setupSaveDataTab() {
        saveDataTabView.isHidden = true
        saveDataTabView.onChooseBackupFolder = { [weak self] in self?.onChooseBackupFolder?() }
        saveDataTabView.onBackupFolderChanged = { [weak self] path in
            guard let self else { return }
            config.saveBackupDir = path
            onConfigChanged?(config, false)
        }
        saveDataTabView.onRevealInFinder = { [weak self] url in self?.onRevealInFinder?(url) }
        saveDataTabView.onToast = { [weak self] msg, sym in self?.onToast?(msg, sym) }
        saveDataTabView.onHintsChanged = { [weak self] in self?.updateHintsIfPossible() }
        scrollContent.addSubview(saveDataTabView)
    }

    private func setupVideoOptions() {
        videoOptionsView.isHidden = true
        videoOptionsView.onHintsChanged = { [weak self] in
            self?.updateHintsIfPossible()
        }
        videoOptionsView.onToggleFullscreen = { [weak self] in
            self?.toggleFullscreen()
        }
        videoOptionsView.onToggleUISounds = { [weak self] in
            self?.toggleUISounds()
        }
        videoOptionsView.onToggleRestoreOnQuit = { [weak self] in
            self?.toggleRestoreDisplayOnQuit()
        }
        videoOptionsView.onRequestConfirmation = { [weak self] title, detail, completion in
            guard let self else {
                completion(false)
                return
            }
            confirmView.present(title: title, detail: detail) { [weak self] keep in
                completion(keep)
                self?.updateHintsIfPossible()
            }
            updateHintsIfPossible()
        }
        scrollContent.addSubview(videoOptionsView)
    }

    private func buildSectionRows() {
        for section in SettingsConfigController.sections {
            let targetStack = stack(for: section.tab)
            let header = ModalSectionHeaderLabel(section.header)
            sectionHeaders.append(header)
            if !targetStack.arrangedSubviews.isEmpty, let prev = targetStack.arrangedSubviews.last {
                targetStack.setCustomSpacing(18, after: prev)
            }
            targetStack.addArrangedSubview(header)
            targetStack.setCustomSpacing(8, after: header)

            for title in section.items {
                let rowIndex = rowViews.count
                let row = SettingsRowView(title: title)
                row.onSelect = { [weak self] in
                    guard let self, mouseGuard.shouldAcceptHover() else { return false }
                    if selectedRow != rowIndex {
                        selectedRow = rowIndex
                        SoundFX.play(.hover)
                        refreshRows()
                        updateHintsIfPossible()
                    }
                    return true
                }
                row.onActivate = { [weak self] in
                    guard let self else { return }
                    selectedRow = rowIndex
                    confirmCurrentRow()
                }
                targetStack.addArrangedSubview(row)
                row.widthAnchor.constraint(equalTo: targetStack.widthAnchor).isActive = true
                rowViews.append(row)
            }
        }
    }

    private func activateLayoutConstraints() {
        let maxCardWidth = card.widthAnchor.constraint(lessThanOrEqualToConstant: max(320, bounds.width - 64))
        let preferredWidth = card.widthAnchor.constraint(equalToConstant: 820)
        preferredWidth.priority = .defaultHigh
        let maxCardHeight = card.heightAnchor.constraint(lessThanOrEqualToConstant: max(200, bounds.height - 48))
        preferredCardWidthConstraint = preferredWidth
        maxCardWidthConstraint = maxCardWidth
        maxCardHeightConstraint = maxCardHeight
        let preferredScrollHeight = scrollView.heightAnchor.constraint(equalTo: scrollContent.heightAnchor)
        preferredScrollHeight.priority = .defaultHigh
        let minScrollContentHeight = scrollContent.heightAnchor.constraint(equalToConstant: 0)
        minScrollContentHeight.priority = .defaultLow

        let titleTop = titleLabel.topAnchor.constraint(equalTo: card.topAnchor, constant: 28)
        let closeTrail = closeButton.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -28)
        let tabTop = tabBar.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 18)
        let scrollTop = scrollView.topAnchor.constraint(equalTo: tabBar.bottomAnchor, constant: 20)
        let scrollLead = scrollView.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 36)
        let scrollTrail = scrollView.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -36)
        let hintsTop = hintsStack.topAnchor.constraint(equalTo: scrollView.bottomAnchor, constant: 24)
        let hintsBot = hintsStack.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -26)
        titleTopConstraint = titleTop
        closeTrailingConstraint = closeTrail
        tabBarTopConstraint = tabTop
        scrollTopConstraint = scrollTop
        scrollLeadingConstraint = scrollLead
        scrollTrailingConstraint = scrollTrail
        hintsTopConstraint = hintsTop
        hintsBottomConstraint = hintsBot

        NSLayoutConstraint.activate([
            maxCardWidth,
            preferredWidth,
            maxCardHeight,

            titleTop,
            titleLabel.centerXAnchor.constraint(equalTo: card.centerXAnchor),

            closeTrail,
            closeButton.centerYAnchor.constraint(equalTo: titleLabel.centerYAnchor),

            tabTop,
            tabBar.centerXAnchor.constraint(equalTo: card.centerXAnchor),

            scrollTop,
            scrollLead,
            scrollTrail,
            preferredScrollHeight,

            scrollContent.topAnchor.constraint(equalTo: scrollView.contentView.topAnchor),
            scrollContent.leadingAnchor.constraint(equalTo: scrollView.contentView.leadingAnchor),
            scrollContent.trailingAnchor.constraint(equalTo: scrollView.contentView.trailingAnchor),
            scrollContent.widthAnchor.constraint(equalTo: scrollView.contentView.widthAnchor),
            minScrollContentHeight,

            hintsTop,
            hintsStack.centerXAnchor.constraint(equalTo: card.centerXAnchor),
            hintsStack.widthAnchor.constraint(lessThanOrEqualTo: card.widthAnchor, constant: -48),
            hintsBot,
        ])

        for contentView in [libraryStack, saveDataTabView, appearanceStack, controllersStack, videoOptionsView] as [NSView] {
            NSLayoutConstraint.activate([
                contentView.topAnchor.constraint(equalTo: scrollContent.topAnchor),
                contentView.leadingAnchor.constraint(equalTo: scrollContent.leadingAnchor),
                contentView.trailingAnchor.constraint(equalTo: scrollContent.trailingAnchor),
                contentView.bottomAnchor.constraint(lessThanOrEqualTo: scrollContent.bottomAnchor),
            ])
        }
    }

    private static func makeTabStack() -> NSStackView {
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.spacing = 12
        stack.alignment = .leading
        stack.translatesAutoresizingMaskIntoConstraints = false
        return stack
    }

    private func stack(for tab: Tab) -> NSStackView {
        switch tab {
        case .library, .saves, .video: libraryStack
        case .appearance: appearanceStack
        case .controllers: controllersStack
        }
    }

    private func rows(for tab: Tab) -> [Row] {
        Row.allCases.filter { $0.tab == tab }
    }

    // MARK: - Tabs & Presentation

    var isConfirmationActive: Bool {
        confirmView.isActive
    }

    /// Cycles tabs (LB/RB, Tab, [ / ]). Ignored while the display confirmation is showing.
    func switchTab(_ delta: Int) {
        guard !confirmView.isActive else {
            SoundFX.play(.blocked)
            Haptics.play(.bump)
            return
        }
        let tabs = Tab.allCases
        let index = tabs.firstIndex(of: activeTab) ?? 0
        selectTab(tabs[(index + delta + tabs.count) % tabs.count])
    }

    private func selectTab(_ tab: Tab) {
        guard tab != activeTab, !confirmView.isActive else { return }
        SoundFX.play(.hover)
        Haptics.play(.tick)
        applyTab(tab)
        updateHintsIfPossible()
    }

    private func applyTab(_ tab: Tab) {
        let previousTab = activeTab
        if window != nil, !isHidden, tab != previousTab {
            let direction: ModalTransitionDirection = tab.rawValue > previousTab.rawValue ? .forward : .back
            scrollContent.layer?.animateContentTransition(direction: direction, duration: 0.16)
        }
        activeTab = tab
        mouseGuard.reset()
        rowViews.forEach { $0.clearHover() }

        libraryStack.isHidden = tab != .library
        saveDataTabView.isHidden = tab != .saves
        appearanceStack.isHidden = tab != .appearance
        videoOptionsView.isHidden = tab != .video
        controllersStack.isHidden = tab != .controllers

        libraryTabButton.setSelected(tab == .library)
        savesTabButton.setSelected(tab == .saves)
        appearanceTabButton.setSelected(tab == .appearance)
        videoTabButton.setSelected(tab == .video)
        controllersTabButton.setSelected(tab == .controllers)

        if tab == .saves {
            videoOptionsView.deactivate()
            saveDataTabView.configure(customBackupDir: config.saveBackupDir)
            saveDataTabView.activate()
        } else if tab == .video {
            saveDataTabView.deactivate()
            videoOptionsView.activate()
        } else {
            saveDataTabView.deactivate()
            videoOptionsView.deactivate()
            let tabRows = rows(for: tab)
            if let currentRow = Row(rawValue: selectedRow), currentRow.tab != tab, let first = tabRows.first {
                selectedRow = first.rawValue
                refreshRows(animated: false)
            }
        }
        scrollView.contentView.scroll(to: .zero)
        scrollView.reflectScrolledClipView(scrollView.contentView)
    }

    /// Handles B / Esc. Returns `true` when consumed (reverting a pending display change or stepping back in Save Data).
    func handleBack() -> Bool {
        if confirmView.isActive {
            confirmView.cancel()
            return true
        }
        if activeTab == .saves {
            return saveDataTabView.handleBack()
        }
        return false
    }

    /// Called when macOS reports a display reconfiguration while Settings is visible.
    func displayConfigurationDidChange() {
        guard !isHidden, activeTab == .video else { return }
        videoOptionsView.reload()
    }

    func audioConfigurationDidChange() {
        guard !isHidden, activeTab == .video else { return }
        videoOptionsView.reloadAudio()
    }

    private func toggleFullscreen() {
        config.fullscreen.toggle()
        SoundFX.play(config.fullscreen ? .toggleOn : .toggleOff)
        Haptics.play(.tick)
        videoOptionsView.fullscreen = config.fullscreen
        onConfigChanged?(config, false)
    }

    /// Pastes a SteamGridDB API key from the clipboard into the Keychain, or removes the stored key.
    private func toggleSteamGridDBKey() {
        defer {
            reloadSteamGridDBKeyState()
            refreshRows()
            updateHintsIfPossible()
        }
        do {
            if hasSteamGridDBKey {
                try steamGridDBKeyManager.clear()
                onToast?("SteamGridDB API key removed", "key.slash")
            } else {
                try steamGridDBKeyManager.saveFromClipboard()
                onToast?("SteamGridDB API key saved to Keychain", "key.fill")
            }
            SoundFX.play(.check)
            Haptics.play(.tick)
        } catch {
            SoundFX.play(.blocked)
            Haptics.play(.bump)
            onToast?(error.localizedDescription, "exclamationmark.triangle.fill")
        }
    }

    /// Reads the Keychain once per change instead of on every row refresh.
    private func reloadSteamGridDBKeyState() {
        hasSteamGridDBKey = steamGridDBKeyManager.hasKey
        steamGridDBKeyStatusText = steamGridDBKeyManager.statusText
    }

    private func toggleUISounds() {
        config.soundsEnabled.toggle()
        SoundFX.isEnabled = config.soundsEnabled
        SoundFX.play(config.soundsEnabled ? .toggleOn : .toggleOff)
        Haptics.play(.tick)
        videoOptionsView.soundsEnabled = config.soundsEnabled
        onConfigChanged?(config, false)
    }

    private func toggleRestoreDisplayOnQuit() {
        config.restoreDisplayOnQuit.toggle()
        SoundFX.play(config.restoreDisplayOnQuit ? .toggleOn : .toggleOff)
        Haptics.play(.tick)
        videoOptionsView.restoreOnQuit = config.restoreDisplayOnQuit
        onConfigChanged?(config, false)
    }

    private func handleCloseButton() {
        onClose?()
    }

    override func layout() {
        let scale = UIScale.factor(for: bounds.size)
        if abs(scale - currentScale) > 0.01 {
            currentScale = scale
            preferredCardWidthConstraint?.constant = round(820 * scale)
            titleLabel.font = .systemFont(ofSize: round(28 * scale), weight: .semibold)
            titleTopConstraint?.constant = round(28 * scale)
            closeButton.updateScale(scale)
            closeTrailingConstraint?.constant = -round(28 * scale)
            tabBar.spacing = round(10 * scale)
            tabBarTopConstraint?.constant = round(18 * scale)
            libraryTabButton.updateScale(scale)
            savesTabButton.updateScale(scale)
            appearanceTabButton.updateScale(scale)
            videoTabButton.updateScale(scale)
            controllersTabButton.updateScale(scale)
            scrollTopConstraint?.constant = round(20 * scale)
            scrollLeadingConstraint?.constant = round(36 * scale)
            scrollTrailingConstraint?.constant = -round(36 * scale)
            hintsStack.spacing = round(20 * scale)
            hintsTopConstraint?.constant = round(24 * scale)
            hintsBottomConstraint?.constant = -round(26 * scale)
            for stack in [libraryStack, appearanceStack, controllersStack] {
                stack.spacing = round(12 * scale)
            }
            for header in sectionHeaders {
                header.updateScale(scale)
            }
            for row in rowViews {
                row.updateScale(scale)
            }
            saveDataTabView.updateScale(scale)
            videoOptionsView.updateScale(scale)
            updateHintsIfPossible()
        }
        maxCardWidthConstraint?.constant = max(320, bounds.width - max(64, round(64 * currentScale)))
        maxCardHeightConstraint?.constant = max(200, bounds.height - max(48, round(48 * currentScale)))
        super.layout()
        mouseGuard.reset()
    }

    func present(
        with config: LauncherConfig,
        controllerStatus: ControllerStatus,
        initialRow: Row = .gamesDir,
        tab: Tab? = nil
    ) {
        self.config = config
        selectedRow = initialRow.rawValue
        mouseGuard.reset()
        rowViews.forEach { $0.clearHover() }
        reloadSteamGridDBKeyState()
        refreshRows(animated: false)
        saveDataTabView.invalidateCache()
        videoOptionsView.fullscreen = config.fullscreen
        videoOptionsView.soundsEnabled = config.soundsEnabled
        videoOptionsView.restoreOnQuit = config.restoreDisplayOnQuit
        videoOptionsView.resetSelection()
        applyTab(tab ?? initialRow.tab)
        updateHints(controllerStatus: controllerStatus)

        modalShell.present(in: self)
        if activeTab != .video, rowViews.indices.contains(selectedRow) {
            rowViews[selectedRow].scrollToVisible(rowViews[selectedRow].bounds.insetBy(dx: 0, dy: -8))
        }
    }

    func setSuspendedForChildModal(_ suspended: Bool) {
        modalShell.setCardSuspended(suspended)
    }

    func dismiss() {
        guard !isHidden else { return }
        // Closing Settings mid-countdown is treated as "Revert" (the safe choice).
        if confirmView.isActive {
            confirmView.cancel()
        }
        saveDataTabView.deactivate()
        videoOptionsView.deactivate()
        modalShell.dismiss(from: self)
    }

    func moveSelection(_ delta: Int) {
        if confirmView.isActive {
            confirmView.moveFocus()
            return
        }
        if activeTab == .saves {
            saveDataTabView.moveSelection(delta)
            return
        }
        if activeTab == .video {
            videoOptionsView.moveSelection(delta)
            return
        }
        let tabRows = rows(for: activeTab)
        guard let currentRow = Row(rawValue: selectedRow),
              let currentIdx = tabRows.firstIndex(of: currentRow),
              case let nextIdx = currentIdx + delta,
              tabRows.indices.contains(nextIdx)
        else {
            SoundFX.play(.blocked)
            Haptics.play(.bump)
            return
        }
        selectedRow = tabRows[nextIdx].rawValue
        mouseGuard.reset()
        rowViews.forEach { $0.clearHover() }
        SoundFX.play(.hover)
        Haptics.play(.tick)
        refreshRows()
        rowViews[selectedRow].scrollToVisible(rowViews[selectedRow].bounds.insetBy(dx: 0, dy: -8))
        updateHintsIfPossible()
    }

    func cycleCurrentRow(step: Int, isRepeat: Bool = false) {
        if confirmView.isActive {
            if !isRepeat {
                confirmView.moveFocus()
            }
            return
        }
        if activeTab == .saves {
            saveDataTabView.cycleCurrentRow(step: step, isRepeat: isRepeat)
            updateHintsIfPossible()
            return
        }
        if activeTab == .video {
            videoOptionsView.cycleCurrentRow(step: step, isRepeat: isRepeat)
            updateHintsIfPossible()
            return
        }
        guard let row = Row(rawValue: selectedRow), let result = SettingsConfigController.cycle(
            row: row,
            step: step,
            isRepeat: isRepeat,
            config: &config,
            lastCustomGamesDir: &lastCustomGamesDir
        ) else { return }
        SoundFX.play(result.sound)
        Haptics.play(result.sound == .blocked ? .bump : .tick)
        guard result.sound != .blocked else { return }
        refreshRows()
        onConfigChanged?(config, result.needsRescan)
    }

    func confirmCurrentRow() {
        if confirmView.isActive {
            confirmView.confirm()
            return
        }
        if activeTab == .saves {
            saveDataTabView.confirmCurrentRow()
            return
        }
        if activeTab == .video {
            videoOptionsView.confirmCurrentRow()
            return
        }
        guard let row = Row(rawValue: selectedRow) else { return }
        switch row {
        case .gamesDir:
            SoundFX.play(.check)
            Haptics.play(.tick)
            onChooseCustomFolder?()
        case .rescanLibrary:
            SoundFX.play(.check)
            Haptics.play(.tick)
            onRescanLibrary?()
        case .steamGridDBKey:
            toggleSteamGridDBKey()
        case .backgroundStyle:
            SoundFX.play(.check)
            Haptics.play(.tick)
        case .onlyNxnative, .onlineMetadata, .showStartupProfilePicker, .pauseGameInBackground, .heroBackdrop,
             .keepScreenAwake, .hapticsEnabled, .interceptHomeButton:
            guard let result = SettingsConfigController.toggle(row: row, config: &config) else { return }
            SoundFX.play(result.sound)
            Haptics.play(result.sound == .blocked ? .bump : .tick)
            guard result.sound != .blocked else { return }
            refreshRows()
            onConfigChanged?(config, result.needsRescan)
        case .showBatteryPercentage, .screensaverTimeout, .returnChordMode:
            cycleCurrentRow(step: 1)
        case .screensaverStyle:
            SoundFX.play(.check)
            Haptics.play(.tick)
            onPreviewScreensaver?()
        }
    }

    private func updateHintsIfPossible() {
        guard let lastControllerStatus else { return }
        updateHints(controllerStatus: lastControllerStatus)
    }

    func updateHints(controllerStatus: ControllerStatus) {
        lastControllerStatus = controllerStatus
        let glyphs = controllerStatus.glyphs
        let tabHint = HintStackBuilder.item(
            symbol: glyphs.lb, label: "Switch Tab", key: "Tab", action: { [weak self] in self?.switchTab(1) }
        )
        let hints: [(symbol: String, controllerText: String, keyboardText: String, action: (() -> Void)?)]

        if confirmView.isActive {
            hints = [
                HintStackBuilder.item(symbol: "dpad", label: "Choose", key: "Arrows"),
                HintStackBuilder.item(
                    symbol: glyphs.a, label: "Confirm", key: "Return", action: { [weak self] in self?.confirmView.confirm() }
                ),
                HintStackBuilder.item(
                    symbol: glyphs.b, label: "Revert", key: "Esc", action: { [weak self] in self?.confirmView.cancel() }
                ),
            ]
        } else {
            let confirmLabel = if activeTab == .saves {
                saveDataTabView.confirmHintLabel
            } else if activeTab == .video {
                videoOptionsView.confirmHintLabel
            } else {
                confirmLabel(for: Row(rawValue: selectedRow))
            }
            hints = [
                tabHint,
                HintStackBuilder.item(symbol: "dpad", label: "Navigate / Adjust", key: "Arrows"),
                HintStackBuilder.item(
                    symbol: glyphs.a, label: confirmLabel, key: "Return",
                    action: { [weak self] in self?.confirmCurrentRow() }
                ),
                HintStackBuilder.item(
                    symbol: glyphs.b, label: "Close", key: "Esc", action: { [weak self] in self?.onClose?() }
                ),
            ]
        }

        HintStackBuilder.populateHintStack(
            hintsStack,
            hints: hints,
            isControllerConnected: controllerStatus.connected,
            fontSize: round(18 * currentScale),
            glyphSize: round(24 * currentScale)
        )
    }

    private func confirmLabel(for row: Row?) -> String {
        switch row {
        case .onlyNxnative, .onlineMetadata, .showStartupProfilePicker, .pauseGameInBackground, .heroBackdrop,
             .keepScreenAwake, .hapticsEnabled, .interceptHomeButton:
            "Toggle"
        case .rescanLibrary:
            "Rescan"
        case .steamGridDBKey:
            hasSteamGridDBKey ? "Remove Key" : "Paste Key"
        case .screensaverStyle:
            "Preview"
        case .gamesDir, .backgroundStyle, .screensaverTimeout, .showBatteryPercentage, .returnChordMode,
             nil:
            "Cycle"
        }
    }

    func updateGamesDir(_ path: String) {
        lastCustomGamesDir = path
        config.gamesDir = [path]
        refreshRows()
        onConfigChanged?(config, true)
    }

    func updateSaveBackupDir(_ path: String?) {
        if let path, !path.isEmpty {
            config.saveBackupDir = path
        } else {
            config.saveBackupDir = nil
        }
        saveDataTabView.updateBackupFolder(path)
        onConfigChanged?(config, false)
    }

    private func refreshRows(animated: Bool = true) {
        let rawDir = config.gamesDir.first ?? "~/Applications/nxnative"
        rowViews[0].configure(
            text: SettingsConfigController.displayLabel(for: rawDir),
            steppable: true,
            selected: selectedRow == 0,
            onStep: { [weak self] step in
                self?.selectedRow = Row.gamesDir.rawValue
                self?.cycleCurrentRow(step: step)
            },
            onBrowse: { [weak self] in
                self?.selectedRow = Row.gamesDir.rawValue
                self?.confirmCurrentRow()
            }
        )
        rowViews[Row.onlyNxnative.rawValue].configure(
            isOn: config.onlyNxnative, selected: selectedRow == Row.onlyNxnative.rawValue, animated: animated
        )
        rowViews[Row.onlineMetadata.rawValue].configure(
            isOn: config.onlineMetadataEnabled, selected: selectedRow == Row.onlineMetadata.rawValue, animated: animated
        )
        rowViews[Row.rescanLibrary.rawValue].configure(
            text: "Refresh Now", steppable: false, selected: selectedRow == Row.rescanLibrary.rawValue
        )
        rowViews[Row.steamGridDBKey.rawValue].configure(
            text: steamGridDBKeyStatusText, steppable: false, selected: selectedRow == Row.steamGridDBKey.rawValue
        )
        rowViews[Row.showStartupProfilePicker.rawValue].configure(
            isOn: config.showStartupProfilePicker,
            selected: selectedRow == Row.showStartupProfilePicker.rawValue,
            animated: animated
        )
        rowViews[Row.returnChordMode.rawValue].configure(
            text: config.returnChordMode.displayName,
            steppable: true,
            selected: selectedRow == Row.returnChordMode.rawValue,
            onStep: { [weak self] step in
                self?.selectedRow = Row.returnChordMode.rawValue
                self?.cycleCurrentRow(step: step)
            }
        )
        let pauseAvailable = config.returnChordMode != .off
        rowViews[Row.pauseGameInBackground.rawValue].configure(
            isOn: pauseAvailable && config.pauseGameInBackground,
            selected: selectedRow == Row.pauseGameInBackground.rawValue,
            animated: animated
        )
        rowViews[Row.pauseGameInBackground.rawValue].setEnabled(pauseAvailable)
        rowViews[Row.interceptHomeButton.rawValue].configure(
            isOn: config.interceptHomeButton,
            selected: selectedRow == Row.interceptHomeButton.rawValue,
            animated: animated
        )
        rowViews[Row.backgroundStyle.rawValue].configure(
            backgroundStyle: config.backgroundStyle,
            selected: selectedRow == Row.backgroundStyle.rawValue,
            onSelect: { [weak self] style in
                guard let self else { return }
                selectedRow = Row.backgroundStyle.rawValue
                config.backgroundStyle = style
                SoundFX.play(.check)
                Haptics.play(.tick)
                refreshRows()
                onConfigChanged?(config, false)
            }
        )
        rowViews[Row.heroBackdrop.rawValue].configure(
            isOn: config.heroBackdropEnabled, selected: selectedRow == Row.heroBackdrop.rawValue, animated: animated
        )
        rowViews[Row.screensaverTimeout.rawValue].configure(
            text: config.screensaverTimeout.displayName,
            steppable: true,
            selected: selectedRow == Row.screensaverTimeout.rawValue,
            onStep: { [weak self] step in
                self?.selectedRow = Row.screensaverTimeout.rawValue
                self?.cycleCurrentRow(step: step)
            }
        )
        rowViews[Row.screensaverStyle.rawValue].configure(
            text: config.screensaverStyle.displayName,
            steppable: true,
            selected: selectedRow == Row.screensaverStyle.rawValue,
            onStep: { [weak self] step in
                self?.selectedRow = Row.screensaverStyle.rawValue
                self?.cycleCurrentRow(step: step)
            }
        )
        rowViews[Row.keepScreenAwake.rawValue].configure(
            isOn: config.keepScreenAwake, selected: selectedRow == Row.keepScreenAwake.rawValue, animated: animated
        )
        rowViews[Row.hapticsEnabled.rawValue].configure(
            isOn: config.hapticsEnabled, selected: selectedRow == Row.hapticsEnabled.rawValue, animated: animated
        )
        rowViews[Row.showBatteryPercentage.rawValue].configure(
            text: config.batteryDisplayMode.displayName,
            steppable: true,
            selected: selectedRow == Row.showBatteryPercentage.rawValue,
            onStep: { [weak self] step in
                self?.selectedRow = Row.showBatteryPercentage.rawValue
                self?.cycleCurrentRow(step: step)
            }
        )
    }
}

private final class FlippedClipView: NSClipView {
    override var isFlipped: Bool {
        true
    }
}
