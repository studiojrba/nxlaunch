import AppKit

/// Actions mode of the Artwork Editor: the slot preview (click / drop target) beside the
/// Choose File, Browse SteamGridDB, Reset Slot, and Reset All rows.
final class ArtworkSlotPanelView: NSView {
    enum Action: Int, CaseIterable {
        case chooseFile
        case browse
        case resetSlot
        case resetAll

        var title: String {
            switch self {
            case .chooseFile: "Choose from File…"
            case .browse: "Browse SteamGridDB"
            case .resetSlot: "Reset to Automatic"
            case .resetAll: "Reset All Artwork"
            }
        }
    }

    var onActivate: ((Action) -> Void)?
    var onSelectionChanged: (() -> Void)?

    let preview = ArtworkPreviewView()
    private let rowsStack = NSStackView()
    private var rows: [Action: OptionRowView] = [:]
    private(set) var selectedAction: Action = .chooseFile
    private(set) var enabledActions: Set<Action> = Set(Action.allCases)
    private var mouseGuard = MouseJitterGuard()
    private var spacingConstraint: NSLayoutConstraint?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setup()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setup() {
        translatesAutoresizingMaskIntoConstraints = false
        rowsStack.orientation = .vertical
        rowsStack.alignment = .leading
        rowsStack.translatesAutoresizingMaskIntoConstraints = false

        for action in Action.allCases {
            let row = OptionRowView(title: action.title)
            row.onHover = { [weak self] in
                guard let self, mouseGuard.shouldAcceptHover() else { return false }
                if selectedAction != action {
                    SoundFX.play(.hover)
                    select(action)
                }
                return true
            }
            row.onActivate = { [weak self] in
                guard let self else { return }
                select(action)
                onActivate?(action)
            }
            rows[action] = row
            rowsStack.addArrangedSubview(row)
            row.widthAnchor.constraint(equalTo: rowsStack.widthAnchor).isActive = true
        }

        addSubview(preview)
        addSubview(rowsStack)
        let spacing = rowsStack.leadingAnchor.constraint(equalTo: preview.trailingAnchor, constant: 28)
        spacingConstraint = spacing
        NSLayoutConstraint.activate([
            preview.leadingAnchor.constraint(equalTo: leadingAnchor),
            preview.topAnchor.constraint(equalTo: topAnchor),
            preview.bottomAnchor.constraint(lessThanOrEqualTo: bottomAnchor),
            spacing,
            rowsStack.topAnchor.constraint(equalTo: topAnchor),
            rowsStack.trailingAnchor.constraint(equalTo: trailingAnchor),
        ])
        select(.chooseFile)
    }

    func updateScale(_ scale: CGFloat) {
        preview.updateScale(scale)
        rowsStack.spacing = round(10 * scale)
        spacingConstraint?.constant = round(28 * scale)
        rows.values.forEach { $0.updateScale(scale) }
    }

    /// Refreshes row values / availability for the active slot.
    func configure(slot: GameArtworkSlot, isCustom: Bool, customCount: Int, hasAPIKey: Bool) {
        rows[.chooseFile]?.configureAction(valueText: "PNG · JPEG · WebP · HEIC · TIFF · ICNS")
        rows[.browse]?.configureAction(
            valueText: hasAPIKey ? "Search \(slot.displayName.lowercased()) art" : "API key required",
            accentValue: !hasAPIKey
        )
        rows[.resetSlot]?.configureAction(valueText: isCustom ? "Custom" : "Automatic", accentValue: isCustom)
        let noun = customCount == 1 ? "custom slot" : "custom slots"
        rows[.resetAll]?.configureAction(
            valueText: customCount == 0 ? "None" : "\(customCount) \(noun)",
            accentValue: customCount > 0
        )
        enabledActions = Set(Action.allCases)
        if !isCustom {
            enabledActions.remove(.resetSlot)
        }
        if customCount == 0 {
            enabledActions.remove(.resetAll)
        }
        for (action, row) in rows {
            row.setRowEnabled(enabledActions.contains(action))
        }
    }

    func isEnabled(_ action: Action) -> Bool {
        enabledActions.contains(action)
    }

    /// Moves the row selection by `delta`; returns `false` at the list edges.
    @discardableResult
    func moveSelection(_ delta: Int) -> Bool {
        let next = selectedAction.rawValue + delta
        guard let action = Action(rawValue: next) else { return false }
        mouseGuard.reset()
        rows.values.forEach { $0.clearHover() }
        select(action)
        return true
    }

    func select(_ action: Action) {
        selectedAction = action
        for (rowAction, row) in rows {
            row.setSelected(rowAction == action)
        }
        onSelectionChanged?()
    }
}
