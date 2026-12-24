import AppKit

/// Title, game subtitle, close button, and the Icon · Background · Cover · Logo tab bar.
final class ArtworkEditorHeaderView: NSView {
    var onClose: (() -> Void)?
    var onSelectSlot: ((GameArtworkSlot) -> Void)?

    private let titleLabel = NSTextField(labelWithString: "Artwork & App Icon")
    private let subtitleLabel = NSTextField(labelWithString: "")
    private let closeButton = ModalCloseButton(accessibilityDescription: "Close Artwork Editor")
    private let tabBar = NSStackView()
    private var tabButtons: [GameArtworkSlot: TabButtonView] = [:]
    private var scaledConstraints: [ScaledConstraint] = []
    private(set) var activeSlot: GameArtworkSlot = .icon

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        translatesAutoresizingMaskIntoConstraints = false

        titleLabel.textColor = Theme.nxWhite
        subtitleLabel.textColor = Theme.mutedText
        subtitleLabel.lineBreakMode = .byTruncatingTail
        closeButton.onClose = { [weak self] in self?.onClose?() }

        tabBar.orientation = .horizontal
        tabBar.alignment = .centerY
        for slot in GameArtworkSlot.allCases {
            let button = TabButtonView(title: slot.displayName, minWidth: 120)
            button.onClick = { [weak self] in
                guard let self, activeSlot != slot else { return }
                onSelectSlot?(slot)
            }
            tabButtons[slot] = button
            tabBar.addArrangedSubview(button)
        }

        for view in [titleLabel, subtitleLabel, closeButton, tabBar] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        NSLayoutConstraint.activate([
            scaled(titleLabel.topAnchor.constraint(equalTo: topAnchor, constant: 4), 4),
            titleLabel.leadingAnchor.constraint(equalTo: leadingAnchor),
            scaled(subtitleLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 4), 4),
            subtitleLabel.leadingAnchor.constraint(equalTo: leadingAnchor),
            scaled(subtitleLabel.trailingAnchor.constraint(lessThanOrEqualTo: closeButton.leadingAnchor, constant: -12), -12),
            closeButton.topAnchor.constraint(equalTo: topAnchor),
            closeButton.trailingAnchor.constraint(equalTo: trailingAnchor),
            scaled(tabBar.topAnchor.constraint(equalTo: subtitleLabel.bottomAnchor, constant: 18), 18),
            tabBar.leadingAnchor.constraint(equalTo: leadingAnchor),
            tabBar.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
        setActiveSlot(.icon)
        updateScale(1.0)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func scaled(_ constraint: NSLayoutConstraint, _ base: CGFloat) -> NSLayoutConstraint {
        scaledConstraints.append(ScaledConstraint(constraint, base))
        return constraint
    }

    var gameTitle: String {
        get { subtitleLabel.stringValue }
        set { subtitleLabel.stringValue = newValue }
    }

    func setActiveSlot(_ slot: GameArtworkSlot) {
        activeSlot = slot
        for (tabSlot, button) in tabButtons {
            button.setSelected(tabSlot == slot)
        }
    }

    func updateScale(_ scale: CGFloat) {
        scaledConstraints.forEach { $0.apply(scale: scale) }
        titleLabel.font = .systemFont(ofSize: round(26 * scale), weight: .bold)
        subtitleLabel.font = .systemFont(ofSize: round(16 * scale), weight: .medium)
        tabBar.spacing = round(10 * scale)
        tabButtons.values.forEach { $0.updateScale(scale) }
        closeButton.updateScale(scale)
    }
}
