import AppKit

/// Fixed-height banner under the Artwork Editor content: shows the macOS `.app` bundle icon sync
/// status on the Icon tab and the slot's help text elsewhere (constant height = no layout shift).
final class ArtworkStatusBannerView: NSView {
    enum Tone {
        case neutral
        case progress
        case success
        case failure
    }

    private let iconView = NSImageView()
    private let spinner = NSProgressIndicator()
    private let label = NSTextField(wrappingLabelWithString: "")
    private var scaledConstraints: [ScaledConstraint] = []
    private var uiScale: CGFloat = 1.0
    private(set) var tone: Tone = .neutral

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.cornerCurve = .continuous
        translatesAutoresizingMaskIntoConstraints = false

        iconView.translatesAutoresizingMaskIntoConstraints = false
        spinner.style = .spinning
        spinner.controlSize = .small
        spinner.isDisplayedWhenStopped = false
        spinner.translatesAutoresizingMaskIntoConstraints = false
        label.isSelectable = false
        label.maximumNumberOfLines = 2
        label.lineBreakMode = .byTruncatingTail
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(iconView)
        addSubview(spinner)
        addSubview(label)

        scaledConstraints = [
            ScaledConstraint(heightAnchor.constraint(equalToConstant: 56), 56),
            ScaledConstraint(iconView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 16), 16),
            ScaledConstraint(label.leadingAnchor.constraint(equalTo: iconView.trailingAnchor, constant: 12), 12),
            ScaledConstraint(label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -16), -16),
        ]
        NSLayoutConstraint.activate(scaledConstraints.map(\.constraint))
        NSLayoutConstraint.activate([
            iconView.centerYAnchor.constraint(equalTo: centerYAnchor),
            spinner.centerXAnchor.constraint(equalTo: iconView.centerXAnchor),
            spinner.centerYAnchor.constraint(equalTo: centerYAnchor),
            label.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
        updateScale(1.0)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    var text: String {
        label.stringValue
    }

    func updateScale(_ scale: CGFloat) {
        uiScale = scale
        scaledConstraints.forEach { $0.apply(scale: scale) }
        layer?.cornerRadius = round(12 * scale)
        label.font = .systemFont(ofSize: round(15 * scale), weight: .medium)
        iconView.symbolConfiguration = .init(pointSize: round(16 * scale), weight: .semibold)
    }

    func show(_ text: String, symbol: String, tone: Tone) {
        self.tone = tone
        label.stringValue = text
        let color: NSColor = switch tone {
        case .neutral, .progress: Theme.mutedText
        case .success: Theme.chargingBattery
        case .failure: Theme.lowBattery
        }
        label.textColor = tone == .neutral ? Theme.mutedText : Theme.nxWhite
        iconView.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        iconView.contentTintColor = color
        iconView.isHidden = tone == .progress
        if tone == .progress {
            spinner.startAnimation(nil)
        } else {
            spinner.stopAnimation(nil)
        }
        layer?.backgroundColor = (tone == .failure ? Theme.lowBattery.withAlphaComponent(0.12) : NSColor(white: 1.0, alpha: 0.05)).cgColor
    }

    func show(bundleStatus status: BundleIconSyncStatus) {
        switch status {
        case .idle:
            show(
                "Setting a custom icon also updates the game's macOS .app bundle icon.",
                symbol: "app.badge",
                tone: .neutral
            )
        case .applying:
            show("Applying to .app bundle…", symbol: "app.badge", tone: .progress)
        case .restoring:
            show("Restoring the original .app bundle icon…", symbol: "app.badge", tone: .progress)
        case let .succeeded(message):
            show(message, symbol: "checkmark.seal.fill", tone: .success)
        case let .failed(message):
            show("macOS app icon not updated: \(message)", symbol: "exclamationmark.triangle.fill", tone: .failure)
        }
    }
}
