import AppKit

/// In-place SteamGridDB browser for the Artwork Editor: a prefilled search field, a matched-game
/// picker, and a thumbnail grid (full-resolution images download only when a tile is chosen).
/// Shows an inline API-key prompt instead when no key is stored in the Keychain.
final class SteamGridDBBrowserView: NSView {
    enum Focus: Equatable {
        case searchField
        case gamePicker
        case tile(Int)
        case keyField
        case pasteKey
        case saveKey
        case keyPage
    }

    var onSelectCandidate: ((SteamGridDBImage) -> Void)?
    var onFocusChanged: (() -> Void)?
    var onKeySaved: (() -> Void)?

    private let service: SteamGridDBService
    private let keyManager: SteamGridDBKeyManager

    private let browseStack = NSStackView()
    let searchField = ArtworkInputFieldView(placeholder: "Search SteamGridDB", symbol: "magnifyingglass", secure: false)
    private let gameRow = OptionRowView(title: "Matched Game")
    private let statusLabel = NSTextField(labelWithString: "")
    let grid = ArtworkCandidateGridView()

    private let keyStack = NSStackView()
    private let keyInfoLabel = NSTextField(wrappingLabelWithString: "")
    let keyField = ArtworkInputFieldView(placeholder: "Paste your SteamGridDB API key", symbol: "key.fill", secure: true)
    private let pasteRow = OptionRowView(title: "Paste Key from Clipboard")
    private let saveRow = OptionRowView(title: "Save Key")
    private let keyPageRow = OptionRowView(title: "Get a Free API Key")

    private(set) var focus: Focus = .searchField
    private(set) var slot: GameArtworkSlot = .icon
    private(set) var hasAPIKey = false
    private(set) var games: [SteamGridDBGame] = []
    private var gameIndex = 0
    private var requestTask: Task<Void, Never>?
    private var generation = 0
    private var gridTopConstraint: NSLayoutConstraint?
    private var mouseGuard = MouseJitterGuard()

    init(service: SteamGridDBService = SteamGridDBService(), keyManager: SteamGridDBKeyManager = SteamGridDBKeyManager()) {
        self.service = service
        self.keyManager = keyManager
        super.init(frame: .zero)
        setup()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        requestTask?.cancel()
    }

    private func setup() {
        translatesAutoresizingMaskIntoConstraints = false

        searchField.onSubmit = { [weak self] text in
            self?.searchField.endEditing()
            self?.runSearch(text)
        }
        searchField.onNavigateOut = { [weak self] delta in
            self?.moveSelection(delta > 0 ? .down : .up)
        }
        searchField.onBeginEditing = { [weak self] in self?.setFocus(.searchField) }
        keyField.onSubmit = { [weak self] text in self?.saveKey(text) }
        keyField.onNavigateOut = { [weak self] delta in
            self?.moveSelection(delta > 0 ? .down : .up)
        }
        keyField.onBeginEditing = { [weak self] in self?.setFocus(.keyField) }

        gameRow.configureChoice(text: "", modified: false) { [weak self] step in
            self?.setFocus(.gamePicker)
            self?.cycleGame(step)
        }
        wireRow(gameRow, focus: .gamePicker)
        pasteRow.configureAction(valueText: "⌘V")
        wireRow(pasteRow, focus: .pasteKey)
        saveRow.configureAction(valueText: "Keychain")
        wireRow(saveRow, focus: .saveKey)
        keyPageRow.configureAction(valueText: "steamgriddb.com")
        wireRow(keyPageRow, focus: .keyPage)

        statusLabel.textColor = Theme.mutedText
        statusLabel.lineBreakMode = .byTruncatingTail

        browseStack.orientation = .vertical
        browseStack.alignment = .leading
        browseStack.translatesAutoresizingMaskIntoConstraints = false
        for view in [searchField, gameRow, statusLabel] as [NSView] {
            browseStack.addArrangedSubview(view)
            view.widthAnchor.constraint(equalTo: browseStack.widthAnchor).isActive = true
        }

        grid.onHoverTile = { [weak self] index in
            guard let self, mouseGuard.shouldAcceptHover(), focus != .tile(index) else { return }
            SoundFX.play(.hover)
            setFocus(.tile(index))
        }
        grid.onActivateTile = { [weak self] index in
            self?.setFocus(.tile(index))
            self?.confirm()
        }

        keyInfoLabel.stringValue = Self.keyPromptText
        keyInfoLabel.textColor = Theme.mutedText
        keyInfoLabel.isSelectable = false
        keyStack.orientation = .vertical
        keyStack.alignment = .leading
        keyStack.translatesAutoresizingMaskIntoConstraints = false
        for view in [keyInfoLabel, keyField, pasteRow, saveRow, keyPageRow] as [NSView] {
            keyStack.addArrangedSubview(view)
            view.widthAnchor.constraint(equalTo: keyStack.widthAnchor).isActive = true
        }

        addSubview(browseStack)
        addSubview(grid)
        addSubview(keyStack)
        let gridTop = grid.topAnchor.constraint(equalTo: browseStack.bottomAnchor, constant: 12)
        gridTopConstraint = gridTop
        NSLayoutConstraint.activate([
            browseStack.topAnchor.constraint(equalTo: topAnchor),
            browseStack.leadingAnchor.constraint(equalTo: leadingAnchor),
            browseStack.trailingAnchor.constraint(equalTo: trailingAnchor),
            gridTop,
            grid.leadingAnchor.constraint(equalTo: leadingAnchor),
            grid.trailingAnchor.constraint(equalTo: trailingAnchor),
            grid.bottomAnchor.constraint(equalTo: bottomAnchor),
            keyStack.topAnchor.constraint(equalTo: topAnchor),
            keyStack.leadingAnchor.constraint(equalTo: leadingAnchor),
            keyStack.trailingAnchor.constraint(equalTo: trailingAnchor),
        ])
        updateScale(1.0)
    }

    private func wireRow(_ row: OptionRowView, focus target: Focus) {
        row.onHover = { [weak self] in
            guard let self, mouseGuard.shouldAcceptHover() else { return false }
            if focus != target {
                SoundFX.play(.hover)
                setFocus(target)
            }
            return true
        }
        row.onActivate = { [weak self] in
            self?.setFocus(target)
            self?.confirm()
        }
    }

    func updateScale(_ scale: CGFloat) {
        gridTopConstraint?.constant = round(12 * scale)
        browseStack.spacing = round(10 * scale)
        keyStack.spacing = round(10 * scale)
        keyStack.setCustomSpacing(round(16 * scale), after: keyInfoLabel)
        statusLabel.font = .systemFont(ofSize: round(15 * scale), weight: .medium)
        keyInfoLabel.font = .systemFont(ofSize: round(16 * scale), weight: .regular)
        searchField.updateScale(scale)
        keyField.updateScale(scale)
        for row in [gameRow, pasteRow, saveRow, keyPageRow] {
            row.updateScale(scale)
        }
        grid.updateScale(scale)
    }

    // MARK: - Presentation

    /// Shows the key prompt or runs a prefilled search for `searchTerm` in the given slot.
    func present(slot: GameArtworkSlot, searchTerm: String) {
        self.slot = slot
        hasAPIKey = keyManager.hasKey
        mouseGuard.reset()
        if searchField.stringValue.isEmpty {
            searchField.stringValue = searchTerm
        }
        if hasAPIKey {
            showBrowse()
            if games.isEmpty {
                runSearch(searchField.stringValue)
            } else {
                loadArtwork()
            }
            setFocus(grid.tiles.isEmpty ? .searchField : .tile(0))
        } else {
            showKeyPrompt(message: nil)
            setFocus(.keyField)
        }
    }

    /// Switches the artwork type while keeping the current search and matched game.
    func switchSlot(_ slot: GameArtworkSlot) {
        guard self.slot != slot else { return }
        self.slot = slot
        guard hasAPIKey, !games.isEmpty else { return }
        loadArtwork()
        setFocus(games.count > 1 ? .gamePicker : .searchField)
    }

    func cancelTasks() {
        requestTask?.cancel()
        requestTask = nil
        grid.clear()
        searchField.endEditing()
        keyField.endEditing()
    }

    /// Clears search state so the next `present` starts fresh for a different game.
    func reset() {
        cancelTasks()
        generation += 1
        games = []
        gameIndex = 0
        searchField.stringValue = ""
        keyField.stringValue = ""
        statusLabel.stringValue = ""
        gameRow.isHidden = true
    }

    /// ⌘V shortcut while the API key prompt is showing.
    func pasteKeyFromClipboard() {
        guard !hasAPIKey else { return }
        setFocus(.pasteKey)
        confirm()
    }

    /// Clears the busy spinner after the editor finishes applying (or failing to apply) a candidate.
    func finishSelection() {
        grid.clearBusy()
    }

    var statusText: String {
        statusLabel.stringValue
    }

    var confirmHintLabel: String {
        switch focus {
        case .searchField: searchField.isEditing ? "Search" : "Edit Search"
        case .gamePicker: "Next Match"
        case .tile: "Apply"
        case .keyField: keyField.isEditing ? "Save Key" : "Enter Key"
        case .pasteKey: "Paste"
        case .saveKey: "Save"
        case .keyPage: "Open"
        }
    }

    var isEditingText: Bool {
        searchField.isEditing || keyField.isEditing
    }

    private func showBrowse() {
        keyStack.isHidden = true
        browseStack.isHidden = false
        grid.isHidden = false
        gameRow.isHidden = games.count <= 1
    }

    private func showKeyPrompt(message: String?) {
        browseStack.isHidden = true
        grid.isHidden = true
        keyStack.isHidden = false
        keyInfoLabel.stringValue = message ?? Self.keyPromptText
        keyInfoLabel.textColor = message == nil ? Theme.mutedText : Theme.lowBattery
    }

    private static let keyPromptText = "SteamGridDB needs a free personal API key. Create one at steamgriddb.com " +
        "(Preferences → API), copy it, then paste it here. It's stored only in your macOS Keychain."

    // MARK: - Networking

    func runSearch(_ term: String) {
        let trimmed = term.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            SoundFX.play(.blocked)
            return
        }
        generation += 1
        let token = generation
        requestTask?.cancel()
        grid.clear()
        games = []
        gameIndex = 0
        gameRow.isHidden = true
        statusLabel.stringValue = "Searching SteamGridDB for “\(trimmed)”…"
        let service = service
        requestTask = Task { [weak self] in
            do {
                let found = try await service.searchGames(term: trimmed)
                guard let self, !Task.isCancelled, generation == token else { return }
                games = found
                updateGameRow()
                if found.isEmpty {
                    statusLabel.stringValue = "No SteamGridDB games matched “\(trimmed)”."
                    setFocus(.searchField)
                } else {
                    loadArtwork()
                }
            } catch {
                guard let self, !Task.isCancelled, generation == token else { return }
                handle(error)
            }
        }
    }

    private func cycleGame(_ step: Int) {
        guard games.count > 1 else {
            SoundFX.play(.blocked)
            return
        }
        gameIndex = (gameIndex + step + games.count) % games.count
        SoundFX.play(.check)
        updateGameRow()
        loadArtwork()
    }

    private func updateGameRow() {
        gameRow.isHidden = games.count <= 1
        guard games.indices.contains(gameIndex) else { return }
        let suffix = games.count > 1 ? "  (\(gameIndex + 1)/\(games.count))" : ""
        gameRow.configureChoice(text: games[gameIndex].name + suffix, modified: false) { [weak self] step in
            self?.setFocus(.gamePicker)
            self?.cycleGame(step)
        }
    }

    private func loadArtwork() {
        guard games.indices.contains(gameIndex) else { return }
        let game = games[gameIndex]
        let slot = slot
        generation += 1
        let token = generation
        requestTask?.cancel()
        grid.clear()
        statusLabel.stringValue = "Loading \(slot.displayName.lowercased()) artwork for \(game.name)…"
        let service = service
        requestTask = Task { [weak self] in
            do {
                let images = try await service.artwork(for: slot, gameID: game.id)
                guard let self, !Task.isCancelled, generation == token else { return }
                grid.setCandidates(Array(images.prefix(36)), slot: slot, service: service)
                statusLabel.stringValue = images.isEmpty
                    ? "No \(slot.displayName.lowercased()) artwork for \(game.name) on SteamGridDB."
                    : "\(images.count) results for \(game.name) · choose one to apply"
                if case .tile = focus {
                    setFocus(grid.tiles.isEmpty ? .searchField : .tile(0))
                }
            } catch {
                guard let self, !Task.isCancelled, generation == token else { return }
                handle(error)
            }
        }
    }

    private func handle(_ error: Error) {
        if let apiError = error as? SteamGridDBError, apiError == .unauthorized || apiError == .missingAPIKey {
            hasAPIKey = false
            showKeyPrompt(message: apiError.localizedDescription)
            setFocus(.keyField)
            return
        }
        statusLabel.stringValue = error.localizedDescription
    }

    private func saveKey(_ text: String) {
        do {
            try keyManager.save(text)
            keyDidSave()
        } catch {
            SoundFX.play(.blocked)
            showKeyPrompt(message: error.localizedDescription)
        }
    }

    private func keyDidSave() {
        keyField.endEditing()
        keyField.stringValue = ""
        hasAPIKey = true
        SoundFX.play(.success)
        onKeySaved?()
        showBrowse()
        runSearch(searchField.stringValue)
        setFocus(.searchField)
    }

    // MARK: - Navigation

    private var keyFocusOrder: [Focus] {
        [.keyField, .pasteKey, .saveKey, .keyPage]
    }

    /// Moves focus in response to D-pad / arrow input. Returns `false` when the move is blocked.
    @discardableResult
    func moveSelection(_ dir: NavDirection) -> Bool {
        searchField.endEditing()
        keyField.endEditing()
        guard let next = nextFocus(from: focus, dir: dir) else {
            SoundFX.play(.blocked)
            Haptics.play(.bump)
            return false
        }
        if dir == .left || dir == .right, focus == .gamePicker {
            cycleGame(dir == .left ? -1 : 1)
            return true
        }
        mouseGuard.reset()
        SoundFX.play(.hover)
        Haptics.play(.tick)
        setFocus(next)
        return true
    }

    private func nextFocus(from current: Focus, dir: NavDirection) -> Focus? {
        if !hasAPIKey {
            guard let idx = keyFocusOrder.firstIndex(of: current) else { return .keyField }
            switch dir {
            case .up: return idx > 0 ? keyFocusOrder[idx - 1] : nil
            case .down: return idx + 1 < keyFocusOrder.count ? keyFocusOrder[idx + 1] : nil
            case .left, .right: return nil
            }
        }
        let pickerVisible = games.count > 1
        let tileCount = grid.tiles.count
        let columns = grid.columns
        switch current {
        case .searchField:
            guard dir == .down else { return nil }
            return pickerVisible ? .gamePicker : (tileCount == 0 ? nil : .tile(0))
        case .gamePicker:
            switch dir {
            case .up: return .searchField
            case .down: return tileCount == 0 ? nil : .tile(0)
            case .left, .right: return .gamePicker
            }
        case let .tile(index):
            switch dir {
            case .left: return index % columns > 0 ? .tile(index - 1) : nil
            case .right: return index % columns < columns - 1 && index + 1 < tileCount ? .tile(index + 1) : nil
            case .up: return index - columns >= 0 ? .tile(index - columns) : (pickerVisible ? .gamePicker : .searchField)
            case .down: return index + columns < tileCount ? .tile(index + columns) : nil
            }
        case .keyField, .pasteKey, .saveKey, .keyPage:
            return .searchField
        }
    }

    func confirm() {
        switch focus {
        case .searchField:
            if searchField.isEditing {
                searchField.endEditing()
                runSearch(searchField.stringValue)
            } else {
                searchField.beginEditing()
            }
        case .gamePicker:
            cycleGame(1)
        case let .tile(index):
            guard grid.tiles.indices.contains(index) else { return }
            SoundFX.play(.check)
            Haptics.play(.tick)
            grid.setBusy(true, at: index)
            onSelectCandidate?(grid.tiles[index].candidate)
        case .keyField:
            if keyField.isEditing {
                saveKey(keyField.stringValue)
            } else {
                keyField.beginEditing()
            }
        case .pasteKey:
            do {
                try keyManager.saveFromClipboard()
                keyDidSave()
            } catch {
                SoundFX.play(.blocked)
                showKeyPrompt(message: error.localizedDescription)
            }
        case .saveKey:
            saveKey(keyField.stringValue)
        case .keyPage:
            if let url = SteamGridDBKeyManager.apiKeyPageURL {
                SoundFX.play(.open)
                _ = NSWorkspace.shared.open(url)
            }
        }
    }

    /// Ends text editing first; returns `true` when Back was consumed inside the browser.
    func handleBack() -> Bool {
        guard isEditingText else { return false }
        searchField.endEditing()
        keyField.endEditing()
        return true
    }

    private func setFocus(_ next: Focus) {
        focus = next
        searchField.setFocused(next == .searchField)
        keyField.setFocused(next == .keyField)
        gameRow.setSelected(next == .gamePicker)
        pasteRow.setSelected(next == .pasteKey)
        saveRow.setSelected(next == .saveKey)
        keyPageRow.setSelected(next == .keyPage)
        if case let .tile(index) = next {
            grid.setFocusedIndex(index)
        } else {
            grid.setFocusedIndex(nil)
        }
        onFocusChanged?()
    }
}
