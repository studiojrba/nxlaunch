import AppKit
import QuartzCore

/// Per-game artwork editor (Icon · Background · Cover · Logo) presented as a child modal of Game
/// Options. Supports file selection, drag & drop, SteamGridDB browsing, per-slot and full resets, and
/// shows live macOS `.app` bundle icon sync status on the Icon tab. Works with controller, keyboard,
/// and mouse.
final class GameArtworkEditorView: NSView {
    enum Mode {
        case actions
        case browse
    }

    var onClose: (() -> Void)?
    var onToast: ((_ message: String, _ symbol: String, _ style: ToastStyle) -> Void)?

    private let modalShell = ModalCardOverlayView(scrimAlpha: 0.70, dismissOnBackdropClick: true)
    private var card: NSView {
        modalShell.card
    }

    let header = ArtworkEditorHeaderView()
    private let contentContainer = NSView()
    let slotPanel = ArtworkSlotPanelView()
    let browser: SteamGridDBBrowserView
    let banner = ArtworkStatusBannerView()
    private let hintsStack = NSStackView()

    private let service: SteamGridDBService
    private let keyManager: SteamGridDBKeyManager
    private var coordinator: GameArtworkCoordinator?
    private(set) var game: GameEntry?
    private(set) var activeSlot: GameArtworkSlot = .icon
    private(set) var mode: Mode = .actions
    private(set) var overrides: [GameArtworkSlot: GameArtworkOverride] = [:]
    private var previewCache: [GameArtworkSlot: ArtworkPreviewView.State] = [:]
    private var loadToken = UUID()
    private(set) var isApplying = false
    private var isFilePanelOpen = false
    private var isControllerConnected = false
    private var currentGlyphs = ControllerGlyphs()
    private var currentScale: CGFloat = 0
    private var scaledConstraints: [ScaledConstraint] = []
    private var hints = ArtworkEditorHints()
    private var loadTask: Task<Void, Never>?
    private var previewTask: Task<Void, Never>?
    private var workTask: Task<Void, Never>?

    init(
        frame frameRect: NSRect = .zero,
        service: SteamGridDBService = SteamGridDBService(),
        keyManager: SteamGridDBKeyManager = SteamGridDBKeyManager()
    ) {
        self.service = service
        self.keyManager = keyManager
        browser = SteamGridDBBrowserView(service: service, keyManager: keyManager)
        super.init(frame: frameRect)
        setup()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        loadTask?.cancel()
        previewTask?.cancel()
        workTask?.cancel()
    }

    // MARK: - Setup

    private func setup() {
        isHidden = true
        modalShell.onBackdropClick = { [weak self] in self?.onClose?() }
        modalShell.canDismissOnBackdropClick = { [weak self] in
            guard let self else { return false }
            return !isApplying && !isFilePanelOpen
        }
        modalShell.install(in: self)

        header.onClose = { [weak self] in self?.onClose?() }
        header.onSelectSlot = { [weak self] slot in
            guard let self, !isFilePanelOpen else { return }
            SoundFX.play(.hover)
            Haptics.play(.tick)
            selectTab(slot)
        }

        slotPanel.onActivate = { [weak self] action in self?.perform(action) }
        slotPanel.onSelectionChanged = { [weak self] in self?.updateHints() }
        slotPanel.preview.onActivate = { [weak self] in self?.chooseFile() }
        slotPanel.preview.onDropFile = { [weak self] url in self?.applyFile(url, source: .dragAndDrop) }
        browser.onSelectCandidate = { [weak self] candidate in self?.applyCandidate(candidate) }
        browser.onFocusChanged = { [weak self] in self?.updateHints() }
        browser.onKeySaved = { [weak self] in
            self?.refreshSlotPanel()
            self?.onToast?("SteamGridDB API key saved to Keychain", "key.fill", .success)
        }
        browser.isHidden = true

        hintsStack.orientation = .horizontal
        hintsStack.alignment = .centerY

        for view in [header, contentContainer, banner, hintsStack] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            card.addSubview(view)
        }
        contentContainer.addSubview(slotPanel)
        contentContainer.addSubview(browser)
        activateConstraints()
    }

    private func scaled(_ constraint: NSLayoutConstraint, _ base: CGFloat) -> NSLayoutConstraint {
        scaledConstraints.append(ScaledConstraint(constraint, base))
        return constraint
    }

    private func activateConstraints() {
        let preferredWidth = scaled(card.widthAnchor.constraint(equalToConstant: 1040), 1040)
        preferredWidth.priority = NSLayoutConstraint.Priority(999)
        let preferredHeight = scaled(card.heightAnchor.constraint(equalToConstant: 800), 800)
        preferredHeight.priority = .defaultHigh
        NSLayoutConstraint.activate([
            preferredWidth,
            preferredHeight,
            scaled(card.widthAnchor.constraint(lessThanOrEqualTo: widthAnchor, constant: -64), -64),
            scaled(card.heightAnchor.constraint(lessThanOrEqualTo: heightAnchor, constant: -64), -64),

            scaled(header.topAnchor.constraint(equalTo: card.topAnchor, constant: 24), 24),
            scaled(header.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 36), 36),
            scaled(header.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -24), -24),

            scaled(contentContainer.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 22), 22),
            scaled(contentContainer.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 36), 36),
            scaled(contentContainer.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -36), -36),
            scaled(contentContainer.bottomAnchor.constraint(equalTo: banner.topAnchor, constant: -18), -18),

            slotPanel.leadingAnchor.constraint(equalTo: contentContainer.leadingAnchor),
            slotPanel.trailingAnchor.constraint(equalTo: contentContainer.trailingAnchor),
            slotPanel.topAnchor.constraint(equalTo: contentContainer.topAnchor),
            slotPanel.bottomAnchor.constraint(equalTo: contentContainer.bottomAnchor),
            browser.leadingAnchor.constraint(equalTo: contentContainer.leadingAnchor),
            browser.trailingAnchor.constraint(equalTo: contentContainer.trailingAnchor),
            browser.topAnchor.constraint(equalTo: contentContainer.topAnchor),
            browser.bottomAnchor.constraint(equalTo: contentContainer.bottomAnchor),

            scaled(banner.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 36), 36),
            scaled(banner.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -36), -36),
            scaled(banner.bottomAnchor.constraint(equalTo: hintsStack.topAnchor, constant: -18), -18),

            hintsStack.centerXAnchor.constraint(equalTo: card.centerXAnchor),
            scaled(hintsStack.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -24), -24),
        ])
    }

    override func layout() {
        super.layout()
        let scale = UIScale.factor(for: bounds.size)
        guard abs(scale - currentScale) > 0.01 else { return }
        currentScale = scale
        scaledConstraints.forEach { $0.apply(scale: scale) }
        hintsStack.spacing = round(24 * scale)
        header.updateScale(scale)
        slotPanel.updateScale(scale)
        browser.updateScale(scale)
        banner.updateScale(scale)
        hints.invalidate()
        updateHints()
    }

    // MARK: - Presentation

    func present(for game: GameEntry, coordinator: GameArtworkCoordinator, controllerStatus: ControllerStatus) {
        self.game = game
        self.coordinator = coordinator
        isControllerConnected = controllerStatus.connected
        currentGlyphs = controllerStatus.glyphs
        overrides = [:]
        previewCache = [:]
        isApplying = false
        let token = UUID()
        loadToken = token
        header.gameTitle = game.title
        browser.reset()
        setMode(.actions, animated: false)
        selectTab(.icon)
        slotPanel.select(.chooseFile)
        modalShell.present(in: self)

        loadTask?.cancel()
        loadTask = Task { [weak self] in
            let loaded = await coordinator.overrides(for: game)
            guard let self, !Task.isCancelled, loadToken == token else { return }
            overrides = loaded
            refreshSlotPanel()
            loadPreview(for: activeSlot)
        }
    }

    func dismiss() {
        guard !isHidden else { return }
        loadToken = UUID()
        loadTask?.cancel()
        previewTask?.cancel()
        browser.cancelTasks()
        modalShell.dismiss(from: self) { [weak self] in
            self?.previewCache = [:]
        }
    }

    func setScrimVisible(_ visible: Bool) {
        modalShell.setScrimVisible(visible)
    }

    func updateControllerStatus(_ status: ControllerStatus) {
        isControllerConnected = status.connected
        currentGlyphs = status.glyphs
        updateHints()
    }

    /// Called by the coordinator after any artwork change (including background bundle syncs).
    func artworkDidChange(for changedGame: GameEntry, slot: GameArtworkSlot?) {
        guard !isHidden, changedGame == game else { return }
        if slot == .icon || slot == nil, overrides[.icon] == nil {
            previewCache[.icon] = nil
            if activeSlot == .icon, !isApplying {
                loadPreview(for: .icon)
            }
        }
    }

    func updateBundleStatus(_ status: BundleIconSyncStatus, for changedGame: GameEntry) {
        guard changedGame == game, activeSlot == .icon else { return }
        banner.show(bundleStatus: status)
    }

    // MARK: - Tabs & state

    func switchTab(_ delta: Int) {
        guard !isFilePanelOpen else { return }
        let slots = GameArtworkSlot.allCases
        guard let index = slots.firstIndex(of: activeSlot) else { return }
        let next = slots[(index + delta + slots.count) % slots.count]
        SoundFX.play(.hover)
        Haptics.play(.tick)
        selectTab(next)
    }

    private func selectTab(_ slot: GameArtworkSlot) {
        activeSlot = slot
        header.setActiveSlot(slot)
        refreshSlotPanel()
        loadPreview(for: slot)
        if mode == .browse {
            browser.switchSlot(slot)
        }
    }

    private func refreshSlotPanel() {
        slotPanel.configure(
            slot: activeSlot,
            isCustom: overrides[activeSlot] != nil,
            customCount: overrides.count,
            hasAPIKey: keyManager.hasKey
        )
        if activeSlot == .icon, let game, let coordinator {
            banner.show(bundleStatus: coordinator.status(for: game))
        } else {
            banner.show(activeSlot.helpText, symbol: "info.circle", tone: .neutral)
        }
        updateHints()
    }

    private func loadPreview(for slot: GameArtworkSlot) {
        previewTask?.cancel()
        if let cached = previewCache[slot] {
            slotPanel.preview.apply(cached)
            return
        }
        guard let game, let assetStore = coordinator?.assetStore else { return }
        slotPanel.preview.apply(.loading)
        let override = overrides[slot]
        previewTask = Task { [weak self] in
            let state = await ArtworkPreviewResolver.resolve(
                slot: slot, game: game, override: override, assetStore: assetStore
            )
            guard let self, !Task.isCancelled, self.game == game else { return }
            previewCache[slot] = state
            if activeSlot == slot {
                slotPanel.preview.apply(state)
            }
        }
    }

    private func setMode(_ next: Mode, animated: Bool) {
        mode = next
        let incoming: NSView = next == .browse ? browser : slotPanel
        let outgoing: NSView = next == .browse ? slotPanel : browser
        if next == .actions {
            browser.cancelTasks()
        }
        incoming.isHidden = false
        guard animated else {
            incoming.alphaValue = 1
            outgoing.isHidden = true
            updateHints()
            return
        }
        incoming.alphaValue = 0
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.18
            ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.22, 1.0, 0.36, 1.0)
            incoming.animator().alphaValue = 1
            outgoing.animator().alphaValue = 0
        } completionHandler: { [weak self, weak outgoing] in
            Task { @MainActor [weak self, weak outgoing] in
                guard let self, let outgoing, mode == next else { return }
                outgoing.isHidden = true
                outgoing.alphaValue = 1
            }
        }
        updateHints()
    }

    // MARK: - Input

    func moveSelection(_ dir: NavDirection) {
        guard !isFilePanelOpen else { return }
        switch mode {
        case .actions:
            let delta = dir == .up ? -1 : (dir == .down ? 1 : 0)
            if delta != 0, slotPanel.moveSelection(delta) {
                SoundFX.play(.hover)
                Haptics.play(.tick)
            } else {
                SoundFX.play(.blocked)
                Haptics.play(.bump)
            }
        case .browse:
            browser.moveSelection(dir)
        }
    }

    func confirmCurrent() {
        guard !isFilePanelOpen else { return }
        switch mode {
        case .actions:
            perform(slotPanel.selectedAction)
        case .browse:
            browser.confirm()
        }
    }

    /// Returns `true` when Back was handled inside the editor (it should stay open).
    func handleBack() -> Bool {
        if isFilePanelOpen {
            return true
        }
        guard mode == .browse else { return false }
        if browser.handleBack() {
            return true
        }
        SoundFX.play(.back)
        Haptics.play(.tick)
        setMode(.actions, animated: true)
        return true
    }

    enum KeyOutcome {
        case handled
        case close
    }

    /// Keyboard routing while the editor is front-most (text fields consume keys while editing).
    func handleKeyDown(keyCode: UInt16, chars: String?, isRepeat: Bool) -> KeyOutcome {
        switch keyCode {
        case 126: moveSelection(.up)
        case 125: moveSelection(.down)
        case 123: moveSelection(.left)
        case 124: moveSelection(.right)
        case 36, 76: confirmCurrent()
        case 53: return handleBack() ? .handled : .close
        case 48:
            if !isRepeat {
                switchTab(NSEvent.modifierFlags.contains(.shift) ? -1 : 1)
            }
        default:
            guard !isRepeat else { return .handled }
            let command = NSEvent.modifierFlags.contains(.command)
            switch chars {
            case "q", "[": switchTab(-1)
            case "e", "]": switchTab(1)
            case "r": resetCurrentSlot()
            case "o" where command, "f": chooseFile()
            case "v" where command: handlePasteShortcut()
            default: break
            }
        }
        return .handled
    }

    func resetCurrentSlot() {
        guard mode == .actions else { return }
        slotPanel.select(.resetSlot)
        perform(.resetSlot)
    }

    func handlePasteShortcut() {
        guard mode == .browse else { return }
        browser.pasteKeyFromClipboard()
    }

    var isEditingText: Bool {
        browser.isEditingText
    }

    private func perform(_ action: ArtworkSlotPanelView.Action) {
        guard let game, !isApplying, slotPanel.isEnabled(action) else {
            SoundFX.play(.blocked)
            Haptics.play(.bump)
            return
        }
        switch action {
        case .chooseFile:
            chooseFile()
        case .browse:
            SoundFX.play(.open)
            Haptics.play(.tick)
            setMode(.browse, animated: true)
            browser.present(slot: activeSlot, searchTerm: game.title)
        case .resetSlot:
            let slot = activeSlot
            runWork(successMessage: "\(slot.displayName) reset to automatic", symbol: "arrow.uturn.backward") { coordinator in
                try await coordinator.reset(slot, for: game)
                return [slot]
            }
        case .resetAll:
            runWork(successMessage: "All artwork reset to automatic", symbol: "arrow.uturn.backward") { coordinator in
                try await coordinator.resetAll(for: game)
                return Set(GameArtworkSlot.allCases)
            }
        }
    }

    // MARK: - Applying artwork

    func chooseFile() {
        guard let game, !isApplying, !isFilePanelOpen else { return }
        let slot = activeSlot
        let panel = NSOpenPanel()
        panel.allowedContentTypes = ArtworkPreviewView.acceptedTypes
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.message = "Choose \(slot.displayName.lowercased()) artwork for \(game.title)"
        panel.prompt = "Use Image"
        isFilePanelOpen = true
        CursorActivity.markMouseActive()
        SoundFX.play(.open)
        panel.begin { [weak self, weak panel] response in
            let url = response == .OK ? panel?.url : nil
            Task { @MainActor [weak self] in
                guard let self else { return }
                isFilePanelOpen = false
                guard let url else { return }
                if activeSlot != slot {
                    selectTab(slot)
                }
                applyFile(url, source: .file)
            }
        }
    }

    func applyFile(_ url: URL, source: GameArtworkSource) {
        guard let game, !isApplying else { return }
        let slot = activeSlot
        runWork(successMessage: "\(slot.displayName) updated", symbol: "photo.fill") { coordinator in
            let data = try await Task.detached(priority: .userInitiated) { try Data(contentsOf: url) }.value
            try await coordinator.apply(imageData: data, to: slot, for: game, source: source, sourceURL: url)
            return [slot]
        }
    }

    private func applyCandidate(_ candidate: SteamGridDBImage) {
        guard let game, !isApplying else {
            browser.finishSelection()
            return
        }
        let slot = activeSlot
        let service = service
        runWork(successMessage: "\(slot.displayName) updated from SteamGridDB", symbol: "photo.fill") { coordinator in
            let data = try await service.downloadImage(candidate.url)
            try await coordinator.apply(
                imageData: data, to: slot, for: game, source: .steamGridDB, sourceURL: candidate.url
            )
            return [slot]
        }
    }

    /// Runs one mutation at a time, then reloads overrides and previews for the touched slots.
    private func runWork(
        successMessage: String,
        symbol: String,
        _ work: @escaping (GameArtworkCoordinator) async throws -> Set<GameArtworkSlot>
    ) {
        guard let coordinator, let game else { return }
        isApplying = true
        slotPanel.preview.apply(.loading)
        updateHints()
        workTask = Task { [weak self] in
            var touched: Set<GameArtworkSlot> = []
            var failure: Error?
            do {
                touched = try await work(coordinator)
            } catch {
                failure = error
            }
            let reloaded = await coordinator.overrides(for: game)
            guard let self, self.game == game else { return }
            isApplying = false
            browser.finishSelection()
            overrides = reloaded
            for slot in touched {
                previewCache[slot] = nil
            }
            if let failure {
                previewCache[activeSlot] = nil
                SoundFX.play(.blocked)
                Haptics.play(.bump)
                onToast?(failure.localizedDescription, "exclamationmark.triangle.fill", .error)
            } else {
                SoundFX.play(.success)
                Haptics.play(.tick)
                onToast?(successMessage, symbol, .success)
                if mode == .browse {
                    setMode(.actions, animated: true)
                }
            }
            refreshSlotPanel()
            loadPreview(for: activeSlot)
        }
    }

    // MARK: - Hints

    private var confirmHintLabel: String {
        guard mode == .actions else { return browser.confirmHintLabel }
        switch slotPanel.selectedAction {
        case .chooseFile: return "Choose File"
        case .browse: return "Browse"
        case .resetSlot: return "Reset"
        case .resetAll: return "Reset All"
        }
    }

    private func updateHints() {
        hints.populate(
            hintsStack,
            state: ArtworkEditorHints.State(
                isBrowsing: mode == .browse,
                confirmLabel: confirmHintLabel,
                showReset: mode == .actions && overrides[activeSlot] != nil,
                isControllerConnected: isControllerConnected,
                glyphs: currentGlyphs,
                scale: currentScale
            ),
            actions: ArtworkEditorHints.Actions(
                switchTab: { [weak self] in self?.switchTab(1) },
                confirm: { [weak self] in self?.confirmCurrent() },
                reset: { [weak self] in self?.resetCurrentSlot() },
                back: { [weak self] in
                    guard let self, !handleBack() else { return }
                    onClose?()
                }
            )
        )
    }
}
