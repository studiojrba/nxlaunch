import AppKit
import QuartzCore

final class GameOptionsView: NSView {
    private enum NavItem {
        case setting(GameSetting)
        case advancedToggle
        case manageSaves
        case editArtwork
        case resetAll
        case envEntry(EnvOverrideEntry)
        case revealURL(URL)
    }

    var onPlay: ((GameEntry) -> Void)?
    var onClose: (() -> Void)?
    var onRevealInFinder: ((URL) -> Void)?
    var onManageSaves: ((GameEntry) -> Void)?
    var onEditArtwork: ((GameEntry) -> Void)?

    private let modalShell = ModalCardOverlayView(scrimAlpha: 0.70, dismissOnBackdropClick: true)

    private var card: NSView {
        modalShell.card
    }

    private let headerView = GameOptionsHeaderView()
    private let scrollView = NSScrollView()
    private let documentView = FlippedView()
    private let rowsStack = NSStackView()
    private let noteDivider = NSView()
    private let noteLabel = NSTextField(wrappingLabelWithString: "")
    private let hintsStack = NSStackView()

    private var store: GameOptionsStore?
    private var navItems: [NavItem] = []
    private var rowViewsByNavIndex: [Int: OptionRowView] = [:]
    private var selectedIndex = 0
    private var currentScale: CGFloat = 1.0
    private var preferredWidthConstraint: NSLayoutConstraint?
    private var preferredHeightConstraint: NSLayoutConstraint?
    private var maxWidthConstraint: NSLayoutConstraint?
    private var maxHeightConstraint: NSLayoutConstraint?
    private var noteMinHeightConstraint: NSLayoutConstraint?
    private var hintsBottomConstraint: NSLayoutConstraint?
    private var isAdvancedExpanded = false
    private var isControllerConnected = false
    private var currentGlyphs = ControllerGlyphs()
    private var mouseGuard = MouseJitterGuard()
    private var loadToken = UUID()
    private var activeProfileSlot = 1
    private var saveDataBadgeText = "Checking…"
    private var saveSummaryTask: Task<Void, Never>?

    deinit {
        saveSummaryTask?.cancel()
    }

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

        modalShell.onBackdropClick = { [weak self] in
            self?.onClose?()
        }
        modalShell.install(in: self)

        headerView.onClose = { [weak self] in self?.onClose?() }

        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = false
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.scrollerStyle = .overlay
        scrollView.borderType = .noBorder
        scrollView.translatesAutoresizingMaskIntoConstraints = false

        documentView.translatesAutoresizingMaskIntoConstraints = false
        rowsStack.orientation = .vertical
        rowsStack.spacing = 8
        rowsStack.alignment = .leading
        rowsStack.translatesAutoresizingMaskIntoConstraints = false
        documentView.addSubview(rowsStack)
        scrollView.documentView = documentView

        noteDivider.wantsLayer = true
        noteDivider.layer?.backgroundColor = Theme.subtleBorder.cgColor
        noteDivider.translatesAutoresizingMaskIntoConstraints = false

        noteLabel.font = .systemFont(ofSize: 15, weight: .regular)
        noteLabel.textColor = Theme.mutedText
        noteLabel.maximumNumberOfLines = 0
        noteLabel.lineBreakMode = .byWordWrapping
        noteLabel.isSelectable = false
        noteLabel.preferredMaxLayoutWidth = 820 - 72
        noteLabel.setContentHuggingPriority(.defaultLow, for: .horizontal)
        noteLabel.setContentCompressionResistancePriority(.fittingSizeCompression, for: .horizontal)
        noteLabel.translatesAutoresizingMaskIntoConstraints = false

        hintsStack.orientation = .horizontal
        hintsStack.spacing = 24
        hintsStack.alignment = .centerY
        hintsStack.translatesAutoresizingMaskIntoConstraints = false

        card.addSubview(headerView)
        card.addSubview(scrollView)
        card.addSubview(noteDivider)
        card.addSubview(noteLabel)
        card.addSubview(hintsStack)

        let maxCardWidth = card.widthAnchor.constraint(lessThanOrEqualTo: widthAnchor, constant: -64)
        let preferredWidth = card.widthAnchor.constraint(equalToConstant: 820)
        preferredWidth.priority = NSLayoutConstraint.Priority(999)
        let maxCardHeight = card.heightAnchor.constraint(lessThanOrEqualTo: heightAnchor, constant: -64)
        let preferredHeight = card.heightAnchor.constraint(equalToConstant: 760)
        preferredHeight.priority = .defaultHigh
        let noteMinH = noteLabel.heightAnchor.constraint(greaterThanOrEqualToConstant: 54)
        let hintsBot = hintsStack.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -24)

        maxWidthConstraint = maxCardWidth
        preferredWidthConstraint = preferredWidth
        maxHeightConstraint = maxCardHeight
        preferredHeightConstraint = preferredHeight
        noteMinHeightConstraint = noteMinH
        hintsBottomConstraint = hintsBot

        NSLayoutConstraint.activate([
            maxCardWidth,
            preferredWidth,
            maxCardHeight,
            preferredHeight,

            headerView.topAnchor.constraint(equalTo: card.topAnchor),
            headerView.leadingAnchor.constraint(equalTo: card.leadingAnchor),
            headerView.trailingAnchor.constraint(equalTo: card.trailingAnchor),

            scrollView.topAnchor.constraint(equalTo: headerView.bottomAnchor, constant: 16),
            scrollView.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 36),
            scrollView.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -36),
            scrollView.bottomAnchor.constraint(equalTo: noteDivider.topAnchor, constant: -16),

            documentView.leadingAnchor.constraint(equalTo: scrollView.contentView.leadingAnchor),
            documentView.trailingAnchor.constraint(equalTo: scrollView.contentView.trailingAnchor),
            documentView.widthAnchor.constraint(equalTo: scrollView.contentView.widthAnchor),

            rowsStack.topAnchor.constraint(equalTo: documentView.topAnchor),
            rowsStack.bottomAnchor.constraint(equalTo: documentView.bottomAnchor),
            rowsStack.leadingAnchor.constraint(equalTo: documentView.leadingAnchor),
            rowsStack.trailingAnchor.constraint(equalTo: documentView.trailingAnchor),

            noteDivider.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 36),
            noteDivider.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -36),
            noteDivider.bottomAnchor.constraint(equalTo: noteLabel.topAnchor, constant: -12),
            noteDivider.heightAnchor.constraint(equalToConstant: 1),

            noteLabel.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 36),
            noteLabel.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -36),
            noteLabel.bottomAnchor.constraint(equalTo: hintsStack.topAnchor, constant: -16),
            noteMinH,

            hintsStack.centerXAnchor.constraint(equalTo: card.centerXAnchor),
            hintsBot,
        ])
    }

    override func layout() {
        super.layout()
        let scale = UIScale.factor(for: bounds.size)
        let cardTargetWidth = min(round(820 * scale), max(0, bounds.width - round(64 * scale)))
        let maxNoteWidth = max(1, cardTargetWidth - round(72 * scale))
        if abs(noteLabel.preferredMaxLayoutWidth - maxNoteWidth) > 0.5 {
            noteLabel.preferredMaxLayoutWidth = maxNoteWidth
        }
        guard abs(scale - currentScale) > 0.01 else { return }
        currentScale = scale

        preferredWidthConstraint?.constant = round(820 * scale)
        preferredHeightConstraint?.constant = round(760 * scale)
        maxWidthConstraint?.constant = -round(64 * scale)
        maxHeightConstraint?.constant = -round(64 * scale)
        headerView.updateScale(scale)
        rowsStack.spacing = round(8 * scale)
        noteLabel.font = .systemFont(ofSize: round(15 * scale), weight: .regular)
        noteMinHeightConstraint?.constant = round(54 * scale)
        hintsStack.spacing = round(24 * scale)
        hintsBottomConstraint?.constant = -round(24 * scale)
        for constraint in card.constraints {
            if constraint.firstItem === scrollView, constraint.firstAttribute == .top {
                constraint.constant = round(16 * scale)
            } else if constraint.firstItem === scrollView, constraint.firstAttribute == .bottom {
                constraint.constant = -round(16 * scale)
            } else if constraint.firstItem === noteDivider, constraint.firstAttribute == .bottom {
                constraint.constant = -round(12 * scale)
            } else if constraint.firstItem === noteLabel, constraint.firstAttribute == .bottom {
                constraint.constant = -round(16 * scale)
            } else if constraint.firstItem === scrollView || constraint.firstItem === noteDivider || constraint.firstItem === noteLabel {
                if constraint.firstAttribute == .leading {
                    constraint.constant = round(36 * scale)
                } else if constraint.firstAttribute == .trailing {
                    constraint.constant = -round(36 * scale)
                }
            }
        }
        for view in rowsStack.arrangedSubviews {
            if let header = view as? ModalSectionHeaderLabel {
                header.updateScale(scale)
            } else if let row = view as? OptionRowView {
                row.updateScale(scale)
            }
        }
        updateHints()
    }

    func present(
        for game: GameEntry,
        icon: NSImage?,
        controllerStatus: ControllerStatus,
        profileName: String? = nil,
        profileSlot: Int = 1,
        profile: PlayerProfile? = nil,
        customBackupDir: String? = nil
    ) {
        let resolvedSlot = profile?.slot ?? profileSlot
        let resolvedProfile = profile ?? PlayerProfile(
            slot: resolvedSlot,
            name: profileName ?? "Player \(resolvedSlot)",
            avatarId: "fox",
            colorToken: "cyan"
        )
        activeProfileSlot = resolvedSlot
        saveDataBadgeText = "Checking…"
        let token = UUID()
        loadToken = token
        isAdvancedExpanded = false
        isControllerConnected = controllerStatus.connected
        currentGlyphs = controllerStatus.glyphs
        mouseGuard.reset()
        store = nil
        navItems = []
        selectedIndex = 0

        headerView.configure(
            title: game.title,
            icon: icon,
            subtitle: game.titleID.isEmpty ? game.bundleID : game.titleID,
            profileName: resolvedProfile.name,
            profile: profile
        )
        showLoadingState()
        updateHints()
        modalShell.present(in: self)

        Task { [weak self] in
            let loaded = await Task.detached(priority: .userInitiated) {
                GameOptionsLoader.load(for: game)
            }.value
            guard let self, loadToken == token, !isHidden else { return }
            let optionsStore = GameOptionsStore(loaded: loaded)
            store = optionsStore
            headerView.updateSubtitle(with: optionsStore)
            rebuildRows(preserveSelectionEnv: nil)
            selectedIndex = 0
            updateHints()
            refreshSelectionStates()
            scrollSelectedRowIntoView()
        }

        saveSummaryTask?.cancel()
        let slot = resolvedSlot
        saveSummaryTask = Task { [weak self] in
            let summaries = await GameSaveService.inspectSlots(
                for: game,
                profiles: [resolvedProfile],
                customBackupDir: customBackupDir
            )
            guard !Task.isCancelled, let self, loadToken == token, !isHidden else { return }
            let target = summaries.first { $0.slot == slot }
            let badge: String
            if let target, target.exists {
                let sizeStr = GameSaveService.formattedByteCount(target.byteSize)
                let backupPart = target.backupCount == 1 ? "1 backup" : "\(target.backupCount) backups"
                badge = "\(sizeStr) · \(backupPart)"
            } else if let target, target.backupCount > 0 {
                let backupPart = target.backupCount == 1 ? "1 backup" : "\(target.backupCount) backups"
                badge = "No live save · \(backupPart)"
            } else {
                badge = "No save data"
            }
            await MainActor.run {
                self.saveDataBadgeText = badge
                self.refreshRowValues(animated: false)
            }
        }
    }

    static let artworkRowTitle = "Artwork & App Icon"
    static let artworkRowValue = "Icon · Background · Cover · Logo"

    func setSuspendedForChildModal(_ suspended: Bool) {
        modalShell.setCardSuspended(suspended)
    }

    /// Titles of the save/artwork action rows currently shown, in display order.
    var actionRowTitles: [String] {
        navItems.compactMap { item -> String? in
            switch item {
            case .manageSaves: "Save Data"
            case .editArtwork: Self.artworkRowTitle
            default: nil
            }
        }
    }

    func dismiss() {
        guard !isHidden else { return }
        loadToken = UUID()
        saveSummaryTask?.cancel()
        saveSummaryTask = nil
        modalShell.dismiss(from: self) { [weak self] in
            self?.store = nil
        }
    }

    func updateControllerStatus(_ status: ControllerStatus) {
        isControllerConnected = status.connected
        currentGlyphs = status.glyphs
        updateHints()
    }

    func moveSelection(_ delta: Int) {
        guard !navItems.isEmpty else { return }
        let next = (selectedIndex + delta + navItems.count) % navItems.count
        guard next != selectedIndex else { return }
        selectedIndex = next
        mouseGuard.reset()
        clearAllHover()
        SoundFX.play(.hover)
        Haptics.play(.tick)
        refreshSelectionStates()
        scrollSelectedRowIntoView()
    }

    func cycleCurrentRow(step: Int, isRepeat: Bool) {
        guard let store, selectedIndex < navItems.count, case let .setting(setting) = navItems[selectedIndex] else {
            return
        }
        guard !store.isLockedByEnv(setting) else {
            if !isRepeat {
                SoundFX.play(.blocked)
                Haptics.play(.bump)
            }
            return
        }
        if store.step(setting, direction: step) {
            SoundFX.play(.check)
            if !isRepeat {
                Haptics.play(.tick)
            }
            refreshRowValues(animated: true)
        } else if !isRepeat {
            SoundFX.play(.blocked)
            Haptics.play(.bump)
        }
    }

    func confirmCurrentRow() {
        guard selectedIndex < navItems.count else { return }
        switch navItems[selectedIndex] {
        case let .setting(setting):
            guard let store else { return }
            if store.isLockedByEnv(setting) {
                SoundFX.play(.blocked)
                Haptics.play(.bump)
                return
            }
            if setting.kind == "toggle" || setting.kind == "choice", store.step(setting, direction: 0) {
                SoundFX.play(.check)
                Haptics.play(.tick)
                refreshRowValues(animated: true)
            }
        case .advancedToggle:
            isAdvancedExpanded.toggle()
            SoundFX.play(isAdvancedExpanded ? .expand : .collapse)
            Haptics.play(.tick)
            rebuildRows(preserveSelectionEnv: "__advanced__")
            if isAdvancedExpanded {
                scrollExpandedAdvancedIntoView()
            }
        case .manageSaves:
            guard let game = store?.game else { return }
            SoundFX.play(.open)
            Haptics.play(.tick)
            onManageSaves?(game)
        case .editArtwork:
            guard let game = store?.game else { return }
            SoundFX.play(.open)
            Haptics.play(.tick)
            onEditArtwork?(game)
        case .resetAll:
            guard let store, store.resetAllToDefaults() else {
                SoundFX.play(.blocked)
                Haptics.play(.bump)
                return
            }
            SoundFX.play(.check)
            Haptics.play(.tick)
            rebuildRows(preserveSelectionEnv: "__advanced__")
        case .envEntry:
            break
        case let .revealURL(url):
            SoundFX.play(.open)
            Haptics.play(.tick)
            onRevealInFinder?(url)
        }
    }

    func resetFocusedOrAll() {
        guard let store else { return }
        if selectedIndex < navItems.count, case let .setting(setting) = navItems[selectedIndex], store.reset(setting) {
            SoundFX.play(.check)
            Haptics.play(.tick)
            refreshRowValues(animated: true)
            return
        }
        if store.resetAllToDefaults() {
            SoundFX.play(.check)
            Haptics.play(.tick)
            refreshRowValues(animated: true)
        } else {
            SoundFX.play(.blocked)
            Haptics.play(.bump)
        }
    }

    func triggerPlay() {
        guard let game = store?.game else { return }
        Haptics.play(.tick)
        onPlay?(game)
    }

    private func showLoadingState() {
        clearRows()
        let label = NSTextField(labelWithString: "Loading game settings…")
        label.font = .systemFont(ofSize: 16, weight: .medium)
        label.textColor = Theme.mutedText
        rowsStack.addArrangedSubview(label)
        noteLabel.stringValue = "Reading launcher.json and env.txt…"
    }

    private func clearRows() {
        rowViewsByNavIndex.removeAll()
        for view in rowsStack.arrangedSubviews {
            rowsStack.removeArrangedSubview(view)
            view.removeFromSuperview()
        }
    }

    private func rebuildRows(preserveSelectionEnv: String?) {
        guard let store else { return }
        clearRows()
        navItems = []
        headerView.updateSubtitle(with: store)

        if !store.hasManifest {
            let infoLabel = NSTextField(wrappingLabelWithString: "No per-game settings manifest (launcher.json) is bundled with this app. You can launch it directly or reveal it in Finder.")
            infoLabel.font = .systemFont(ofSize: 16, weight: .regular)
            infoLabel.textColor = Theme.mutedText
            infoLabel.isSelectable = false
            infoLabel.translatesAutoresizingMaskIntoConstraints = false
            rowsStack.addArrangedSubview(infoLabel)
            infoLabel.widthAnchor.constraint(equalTo: rowsStack.widthAnchor).isActive = true

            addActionRow(title: Self.artworkRowTitle, valueText: Self.artworkRowValue, item: .editArtwork)
            addActionRow(
                title: "Reveal App in Finder",
                valueText: store.game.appURL.lastPathComponent,
                item: .revealURL(store.game.appURL)
            )
            restoreSelection(preserveSelectionEnv: preserveSelectionEnv)
            refreshSelectionStates()
            return
        }

        addSectionHeader("SAVES & ARTWORK", topSpacing: false)
        addActionRow(
            title: "Save Data",
            valueText: saveDataBadgeText,
            accentValue: false,
            item: .manageSaves
        )
        addActionRow(title: Self.artworkRowTitle, valueText: Self.artworkRowValue, item: .editArtwork)

        let basicSections = store.sections(basic: true)
        for section in basicSections {
            addSectionHeader(section, topSpacing: true)
            for setting in store.rows(in: section, basic: true) {
                addSettingRow(setting, store: store)
            }
        }

        if store.hasAdvancedSettings() || !store.envData.entries.isEmpty || store.modifiedCount() > 0 {
            let advModified = store.modifiedCount(basic: false)
            let badgeText = advModified > 0
                ? "\(advModified) modified  ·  \(isAdvancedExpanded ? "Hide" : "Show")"
                : (isAdvancedExpanded ? "Hide" : "Show")
            addSectionHeader("ADVANCED", topSpacing: true)
            addActionRow(
                title: "Advanced Settings",
                valueText: badgeText,
                accentValue: advModified > 0,
                item: .advancedToggle
            )
        }

        if isAdvancedExpanded {
            for section in store.sections(basic: false) {
                addSectionHeader(section, topSpacing: true)
                for setting in store.rows(in: section, basic: false) {
                    addSettingRow(setting, store: store)
                }
            }
            if !store.envData.entries.isEmpty {
                addSectionHeader("ENV FILE OVERRIDES", topSpacing: true)
                for entry in store.envData.entries {
                    addEnvEntryRow(entry)
                }
            }
            addSectionHeader("UTILITIES", topSpacing: true)
            if let envURL = store.envData.playerEnvURL ?? store.envData.bundleEnvURL {
                addActionRow(
                    title: "Reveal env.txt in Finder",
                    valueText: envURL.lastPathComponent,
                    item: .revealURL(envURL)
                )
            }
            addActionRow(
                title: "Reveal App in Finder",
                valueText: store.game.appURL.lastPathComponent,
                item: .revealURL(store.game.appURL)
            )
            let totalModified = store.modifiedCount()
            if totalModified > 0 {
                let noun = totalModified == 1 ? "setting" : "settings"
                addActionRow(
                    title: "Reset All to Defaults",
                    valueText: "\(totalModified) \(noun)",
                    accentValue: true,
                    item: .resetAll
                )
            }
        }

        mouseGuard.reset()
        clearAllHover()
        restoreSelection(preserveSelectionEnv: preserveSelectionEnv)
        refreshSelectionStates()
        scrollSelectedRowIntoView()
    }

    private func refreshRowValues(animated: Bool) {
        guard let store else { return }
        headerView.updateSubtitle(with: store)
        for (navIndex, item) in navItems.enumerated() {
            guard let row = rowViewsByNavIndex[navIndex] else { continue }
            switch item {
            case let .setting(setting):
                configureSettingRow(row, setting: setting, navIndex: navIndex, store: store, animated: animated)
            case .advancedToggle:
                let advModified = store.modifiedCount(basic: false)
                let badgeText = advModified > 0
                    ? "\(advModified) modified  ·  \(isAdvancedExpanded ? "Hide" : "Show")"
                    : (isAdvancedExpanded ? "Hide" : "Show")
                row.configureAction(valueText: badgeText, accentValue: advModified > 0)
            case .manageSaves:
                row.configureAction(valueText: saveDataBadgeText, accentValue: false)
            case .resetAll:
                let totalModified = store.modifiedCount()
                let noun = totalModified == 1 ? "setting" : "settings"
                row.configureAction(valueText: "\(totalModified) \(noun)", accentValue: totalModified > 0)
            case .envEntry, .revealURL, .editArtwork:
                break
            }
        }
        refreshSelectionStates()
    }

    private func restoreSelection(preserveSelectionEnv: String?) {
        if preserveSelectionEnv == "__advanced__",
           let advIdx = navItems.firstIndex(where: {
               if case .advancedToggle = $0 {
                   return true
               }
               return false
           })
        {
            selectedIndex = advIdx
            return
        }
        if let env = preserveSelectionEnv,
           let idx = navItems.firstIndex(where: {
               if case let .setting(s) = $0 {
                   return s.env == env
               }
               return false
           })
        {
            selectedIndex = idx
            return
        }
        selectedIndex = min(selectedIndex, max(0, navItems.count - 1))
    }

    private func addSectionHeader(_ title: String, topSpacing: Bool) {
        if topSpacing, let last = rowsStack.arrangedSubviews.last {
            rowsStack.setCustomSpacing(20, after: last)
        }
        let header = ModalSectionHeaderLabel(title)
        header.updateScale(currentScale)
        rowsStack.addArrangedSubview(header)
        rowsStack.setCustomSpacing(round(6 * currentScale), after: header)
    }

    private func addSettingRow(_ setting: GameSetting, store: GameOptionsStore) {
        let navIndex = navItems.count
        navItems.append(.setting(setting))
        let row = OptionRowView(title: setting.label)
        row.updateScale(currentScale)
        configureSettingRow(row, setting: setting, navIndex: navIndex, store: store, animated: false)
        wireRowCallbacks(row, navIndex: navIndex)
        rowsStack.addArrangedSubview(row)
        row.widthAnchor.constraint(equalTo: rowsStack.widthAnchor).isActive = true
        rowViewsByNavIndex[navIndex] = row
    }

    private func configureSettingRow(
        _ row: OptionRowView,
        setting: GameSetting,
        navIndex: Int,
        store: GameOptionsStore,
        animated: Bool
    ) {
        let currentValue = store.value(for: setting)
        let isModified = store.isModified(setting)
        let displayText = setting.displayLabel(for: currentValue, handheld: store.isHandheldMode)

        if store.isLockedByEnv(setting) {
            row.configureLocked(valueText: displayText)
        } else if setting.kind == "toggle" {
            row.configureToggle(isOn: currentValue == setting.onValue, modified: isModified, animated: animated)
        } else if setting.kind == "range" {
            let fraction: CGFloat = if let lo = setting.min, let hi = setting.max, hi > lo,
                                       let cur = Double(currentValue)
            {
                CGFloat((cur - lo) / (hi - lo))
            } else {
                0
            }
            row.configureRange(text: displayText, fraction: fraction, modified: isModified) { [weak self] dir in
                self?.selectNavIndex(navIndex, playSound: false)
                self?.cycleCurrentRow(step: dir, isRepeat: false)
            }
        } else {
            row.configureChoice(text: displayText, modified: isModified) { [weak self] dir in
                self?.selectNavIndex(navIndex, playSound: false)
                self?.cycleCurrentRow(step: dir, isRepeat: false)
            }
        }
    }

    private func addActionRow(title: String, valueText: String, accentValue: Bool = false, item: NavItem) {
        let navIndex = navItems.count
        navItems.append(item)
        let row = OptionRowView(title: title)
        row.updateScale(currentScale)
        row.configureAction(valueText: valueText, accentValue: accentValue)
        wireRowCallbacks(row, navIndex: navIndex)
        rowsStack.addArrangedSubview(row)
        row.widthAnchor.constraint(equalTo: rowsStack.widthAnchor).isActive = true
        rowViewsByNavIndex[navIndex] = row
    }

    private func addEnvEntryRow(_ entry: EnvOverrideEntry) {
        let navIndex = navItems.count
        navItems.append(.envEntry(entry))
        let row = OptionRowView(title: entry.key)
        row.updateScale(currentScale)
        row.configureLocked(valueText: "\(entry.value)  (\(entry.source.rawValue))")
        wireRowCallbacks(row, navIndex: navIndex)
        rowsStack.addArrangedSubview(row)
        row.widthAnchor.constraint(equalTo: rowsStack.widthAnchor).isActive = true
        rowViewsByNavIndex[navIndex] = row
    }

    private func wireRowCallbacks(_ row: OptionRowView, navIndex: Int) {
        row.onHover = { [weak self] in
            guard let self, mouseGuard.shouldAcceptHover() else { return false }
            selectNavIndex(navIndex, playSound: true)
            return true
        }
        row.onActivate = { [weak self] in
            guard let self else { return }
            selectedIndex = navIndex
            refreshSelectionStates()
            confirmCurrentRow()
        }
    }

    private func clearAllHover() {
        for row in rowViewsByNavIndex.values {
            row.clearHover()
        }
    }

    private func selectNavIndex(_ index: Int, playSound: Bool) {
        guard index >= 0, index < navItems.count, selectedIndex != index else { return }
        selectedIndex = index
        if playSound {
            SoundFX.play(.hover)
        }
        refreshSelectionStates()
    }

    private func refreshSelectionStates() {
        for (idx, row) in rowViewsByNavIndex {
            row.setSelected(idx == selectedIndex)
        }
        updateNoteFooter()
        updateHints()
    }

    private func updateNoteFooter() {
        guard selectedIndex < navItems.count else {
            noteLabel.stringValue = ""
            return
        }
        switch navItems[selectedIndex] {
        case let .setting(setting):
            if store?.isLockedByEnv(setting) == true {
                noteLabel.stringValue = "Locked by env.txt override. Edit or remove it in env.txt to change here."
            } else if !setting.note.isEmpty {
                noteLabel.stringValue = setting.note
            } else {
                noteLabel.stringValue = "Default: \(setting.displayLabel(for: setting.def, handheld: store?.isHandheldMode ?? false))"
            }
        case .advancedToggle:
            noteLabel.stringValue = "Show or hide advanced graphics, performance, and env.txt overrides."
        case .manageSaves:
            noteLabel.stringValue = "Inspect, back up, restore, or copy save data for this game."
        case .editArtwork:
            noteLabel.stringValue = "Customize the icon, background, cover, and logo. A custom icon also updates the macOS app icon."
        case .resetAll:
            noteLabel.stringValue = "Resets every modified per-game setting back to its bundled default value."
        case let .envEntry(entry):
            noteLabel.stringValue = "Set by \(entry.source.rawValue) env.txt (\(entry.key)=\(entry.value))."
        case let .revealURL(url):
            noteLabel.stringValue = url.path
        }
    }

    private func scrollSelectedRowIntoView() {
        layoutSubtreeIfNeeded()
        guard let row = rowViewsByNavIndex[selectedIndex] else { return }
        if scrollView.scrollSubviewIntoView(row, in: documentView, padding: 8) {
            mouseGuard.reset()
            clearAllHover()
        }
    }

    private func scrollExpandedAdvancedIntoView() {
        layoutSubtreeIfNeeded()
        guard let toggleRow = rowViewsByNavIndex[selectedIndex],
              let lastView = rowsStack.arrangedSubviews.last
        else { return }
        let toggleFrame = toggleRow.convert(toggleRow.bounds, to: documentView)
        let lastFrame = lastView.convert(lastView.bounds, to: documentView)
        let viewH = scrollView.contentView.bounds.height
        let maxScrollY = max(0, documentView.frame.height - viewH)
        let curY = scrollView.contentView.bounds.origin.y
        let targetY = min(maxScrollY, min(lastFrame.maxY + 8 - viewH, max(0, toggleFrame.minY - 8)))
        guard targetY > curY + 0.5 else { return }

        mouseGuard.reset()
        clearAllHover()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.22
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            scrollView.contentView.animator().setBoundsOrigin(NSPoint(x: 0, y: targetY))
        } completionHandler: { [weak self] in
            Task { @MainActor [weak self] in
                guard let self else { return }
                mouseGuard.reset()
                scrollView.reflectScrolledClipView(scrollView.contentView)
            }
        }
    }

    private func updateHints() {
        var hints: [(symbol: String, controllerText: String, keyboardText: String, action: (() -> Void)?)] = []

        if selectedIndex < navItems.count {
            switch navItems[selectedIndex] {
            case let .setting(setting):
                let locked = store?.isLockedByEnv(setting) == true
                if !locked {
                    if setting.kind == "toggle" {
                        hints.append(
                            HintStackBuilder.item(
                                symbol: currentGlyphs.a, label: "Toggle", key: "Return",
                                action: { [weak self] in self?.confirmCurrentRow() }
                            )
                        )
                    } else if setting.kind == "choice" {
                        hints.append(
                            HintStackBuilder.item(
                                symbol: currentGlyphs.a, label: "Cycle", key: "Return",
                                action: { [weak self] in self?.confirmCurrentRow() }
                            )
                        )
                    }
                    hints.append(HintStackBuilder.item(symbol: "arrow.left.arrow.right", label: "Adjust", key: "←/→"))
                }
            case .advancedToggle:
                hints.append(
                    HintStackBuilder.item(
                        symbol: currentGlyphs.a,
                        label: isAdvancedExpanded ? "Collapse" : "Expand",
                        key: "Return",
                        action: { [weak self] in self?.confirmCurrentRow() }
                    )
                )
            case .resetAll:
                hints.append(
                    HintStackBuilder.item(
                        symbol: currentGlyphs.a,
                        label: "Reset All",
                        key: "Return",
                        action: { [weak self] in self?.confirmCurrentRow() }
                    )
                )
            case .revealURL:
                hints.append(
                    HintStackBuilder.item(
                        symbol: currentGlyphs.a, label: "Reveal", key: "Return",
                        action: { [weak self] in self?.confirmCurrentRow() }
                    )
                )
            case .manageSaves:
                hints.append(
                    HintStackBuilder.item(
                        symbol: currentGlyphs.a, label: "Open Saves", key: "Return",
                        action: { [weak self] in self?.confirmCurrentRow() }
                    )
                )
            case .editArtwork:
                hints.append(
                    HintStackBuilder.item(
                        symbol: currentGlyphs.a, label: "Edit Artwork", key: "Return",
                        action: { [weak self] in self?.confirmCurrentRow() }
                    )
                )
            case .envEntry:
                break
            }
        }

        hints.append(
            HintStackBuilder.item(symbol: currentGlyphs.x, label: "Play", key: "P", action: { [weak self] in self?.triggerPlay() })
        )
        if store?.hasManifest == true {
            hints.append(
                HintStackBuilder.item(
                    symbol: currentGlyphs.l3, label: "Reset", key: "R",
                    action: { [weak self] in self?.resetFocusedOrAll() }
                )
            )
        }
        hints.append(
            HintStackBuilder.item(symbol: currentGlyphs.b, label: "Back", key: "Esc", action: { [weak self] in self?.onClose?() })
        )
        HintStackBuilder.populateHintStack(
            hintsStack,
            hints: hints,
            isControllerConnected: isControllerConnected,
            fontSize: round(18 * currentScale),
            glyphSize: round(22 * currentScale)
        )
    }
}
