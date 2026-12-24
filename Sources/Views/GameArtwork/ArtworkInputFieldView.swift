import AppKit

/// Rounded single-line text input for the Artwork Editor (SteamGridDB search and API key entry).
/// While editing, Return submits, Esc / ↑ / ↓ / Tab end editing and hand navigation back to the modal,
/// so keyboard, controller, and mouse focus stay in sync.
final class ArtworkInputFieldView: NSView, NSTextFieldDelegate {
    var onSubmit: ((String) -> Void)?
    var onNavigateOut: ((_ delta: Int) -> Void)?
    var onCancelEditing: (() -> Void)?
    var onBeginEditing: (() -> Void)?
    var onTextChanged: ((String) -> Void)?

    let field: NSTextField
    private let iconView = NSImageView()
    private var scaledConstraints: [ScaledConstraint] = []
    private var isFocused = false
    private var uiScale: CGFloat = 1.0

    init(placeholder: String, symbol: String, secure: Bool) {
        field = secure ? NSSecureTextField(string: "") : NSTextField(string: "")
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerCurve = .continuous
        layer?.backgroundColor = NSColor(white: 1.0, alpha: 0.06).cgColor
        translatesAutoresizingMaskIntoConstraints = false

        iconView.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        iconView.contentTintColor = Theme.mutedText
        iconView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(iconView)

        field.placeholderString = placeholder
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.textColor = Theme.nxWhite
        field.usesSingleLineMode = true
        field.lineBreakMode = .byTruncatingTail
        field.cell?.isScrollable = true
        field.delegate = self
        field.setAccessibilityLabel(placeholder)
        field.translatesAutoresizingMaskIntoConstraints = false
        addSubview(field)

        scaledConstraints = [
            ScaledConstraint(heightAnchor.constraint(equalToConstant: 48), 48),
            ScaledConstraint(iconView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14), 14),
            ScaledConstraint(field.leadingAnchor.constraint(equalTo: iconView.trailingAnchor, constant: 10), 10),
            ScaledConstraint(field.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -14), -14),
        ]
        NSLayoutConstraint.activate(scaledConstraints.map(\.constraint))
        NSLayoutConstraint.activate([
            iconView.centerYAnchor.constraint(equalTo: centerYAnchor),
            field.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
        updateScale(1.0)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    var stringValue: String {
        get { field.stringValue }
        set { field.stringValue = newValue }
    }

    var isEditing: Bool {
        field.currentEditor() != nil
    }

    func updateScale(_ scale: CGFloat) {
        uiScale = scale
        scaledConstraints.forEach { $0.apply(scale: scale) }
        layer?.cornerRadius = round(12 * scale)
        field.font = .systemFont(ofSize: round(17 * scale), weight: .medium)
        iconView.symbolConfiguration = .init(pointSize: round(15 * scale), weight: .semibold)
        applyChrome()
    }

    func setFocused(_ focused: Bool) {
        guard isFocused != focused else { return }
        isFocused = focused
        applyChrome()
    }

    func beginEditing() {
        guard let window, !isEditing else { return }
        window.makeFirstResponder(field)
        field.currentEditor()?.selectedRange = NSRange(location: field.stringValue.count, length: 0)
        onBeginEditing?()
    }

    func endEditing() {
        guard isEditing, let window else { return }
        window.makeFirstResponder(nil)
    }

    private func applyChrome() {
        layer?.borderWidth = max(1.5, round(2 * uiScale))
        layer?.borderColor = (isFocused ? Theme.nxWhite : Theme.subtleBorder).cgColor
    }

    // MARK: - NSTextFieldDelegate

    func controlTextDidBeginEditing(_ obj: Notification) {
        onBeginEditing?()
    }

    func controlTextDidChange(_ obj: Notification) {
        onTextChanged?(field.stringValue)
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        switch commandSelector {
        case #selector(NSResponder.insertNewline(_:)):
            onSubmit?(field.stringValue)
            return true
        case #selector(NSResponder.cancelOperation(_:)):
            endEditing()
            onCancelEditing?()
            return true
        case #selector(NSResponder.moveUp(_:)):
            endEditing()
            onNavigateOut?(-1)
            return true
        case #selector(NSResponder.moveDown(_:)), #selector(NSResponder.insertTab(_:)):
            endEditing()
            onNavigateOut?(1)
            return true
        default:
            return false
        }
    }
}
