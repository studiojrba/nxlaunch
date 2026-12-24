import AppKit
import QuartzCore

/// Selectable SteamGridDB thumbnail tile showing the candidate's full-resolution pixel dimensions.
final class ArtworkCandidateTileView: NSView, HoverResettable {
    var onHover: (() -> Void)?
    var onActivate: (() -> Void)?

    let candidate: SteamGridDBImage
    private let imageView = NSImageView()
    private let sizeLabel = NSTextField(labelWithString: "")
    private let spinner = NSProgressIndicator()
    private var trackingAreaRef: NSTrackingArea?
    private var isHovered = false
    private(set) var isFocused = false
    private var isBusy = false
    private var uiScale: CGFloat = 1.0
    private var scaledConstraints: [ScaledConstraint] = []

    init(candidate: SteamGridDBImage) {
        self.candidate = candidate
        super.init(frame: .zero)
        setup()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setup() {
        wantsLayer = true
        layer?.cornerCurve = .continuous
        layer?.masksToBounds = true
        layer?.backgroundColor = NSColor(white: 1.0, alpha: 0.06).cgColor
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityLabel("SteamGridDB artwork \(candidate.dimensionsText)")

        imageView.imageScaling = .scaleProportionallyUpOrDown
        imageView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(imageView)

        sizeLabel.stringValue = "  \(candidate.dimensionsText)  "
        sizeLabel.textColor = Theme.nxWhite
        sizeLabel.wantsLayer = true
        sizeLabel.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.66).cgColor
        sizeLabel.layer?.cornerCurve = .continuous
        sizeLabel.translatesAutoresizingMaskIntoConstraints = false
        addSubview(sizeLabel)

        spinner.style = .spinning
        spinner.controlSize = .small
        spinner.isDisplayedWhenStopped = false
        spinner.translatesAutoresizingMaskIntoConstraints = false
        addSubview(spinner)

        scaledConstraints = [
            ScaledConstraint(imageView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 6), 6),
            ScaledConstraint(imageView.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6), -6),
            ScaledConstraint(imageView.topAnchor.constraint(equalTo: topAnchor, constant: 6), 6),
            ScaledConstraint(imageView.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -6), -6),
            ScaledConstraint(sizeLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6), -6),
            ScaledConstraint(sizeLabel.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -6), -6),
        ]
        NSLayoutConstraint.activate(scaledConstraints.map(\.constraint))
        NSLayoutConstraint.activate([
            spinner.centerXAnchor.constraint(equalTo: centerXAnchor),
            spinner.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
        spinner.startAnimation(nil)
        updateScale(1.0)
    }

    func updateScale(_ scale: CGFloat) {
        uiScale = scale
        scaledConstraints.forEach { $0.apply(scale: scale) }
        layer?.cornerRadius = round(10 * scale)
        sizeLabel.font = .monospacedDigitSystemFont(ofSize: round(11 * scale), weight: .semibold)
        sizeLabel.layer?.cornerRadius = round(5 * scale)
        applyVisualState(animated: false)
    }

    func setThumbnail(_ image: NSImage?) {
        if image != nil || !isBusy {
            spinner.stopAnimation(nil)
        }
        imageView.image = image
    }

    /// Shows a spinner while the full-resolution image downloads after selection.
    func setBusy(_ busy: Bool) {
        isBusy = busy
        if busy {
            spinner.startAnimation(nil)
        } else {
            spinner.stopAnimation(nil)
        }
    }

    func setFocused(_ focused: Bool) {
        guard isFocused != focused else { return }
        isFocused = focused
        applyVisualState(animated: true)
    }

    private func applyVisualState(animated: Bool) {
        let scale: CGFloat = isFocused ? 1.05 : (isHovered ? 1.025 : 1.0)
        let borderColor: CGColor = isFocused
            ? Theme.nxWhite.cgColor
            : (isHovered ? Theme.nxWhite.withAlphaComponent(0.55).cgColor : NSColor(white: 1.0, alpha: 0.14).cgColor)
        let borderWidth = max(1.5, round((isFocused ? 3 : 1.5) * uiScale))
        let apply = {
            self.layer?.borderColor = borderColor
            self.layer?.borderWidth = borderWidth
            let size = self.bounds.size
            guard size.width > 0, size.height > 0 else { return }
            self.layer?.setAffineTransform(
                CGAffineTransform(translationX: size.width * (1 - scale) / 2, y: size.height * (1 - scale) / 2)
                    .scaledBy(x: scale, y: scale)
            )
        }
        if animated {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.14
                ctx.allowsImplicitAnimation = true
                apply()
            }
        } else {
            apply()
        }
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        applyVisualState(animated: false)
        CATransaction.commit()
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingAreaRef {
            removeTrackingArea(trackingAreaRef)
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .cursorUpdate, .activeInKeyWindow, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingAreaRef = area
    }

    override func cursorUpdate(with event: NSEvent) {
        guard CursorActivity.canHover(self, with: event) else { return }
        NSCursor.pointingHand.set()
    }

    override func mouseEntered(with event: NSEvent) {
        guard CursorActivity.canHover(self, with: event) else { return }
        isHovered = true
        applyVisualState(animated: true)
        onHover?()
    }

    override func mouseExited(with event: NSEvent) {
        clearHoverState()
    }

    func clearHoverState() {
        guard isHovered else { return }
        isHovered = false
        applyVisualState(animated: true)
    }

    override func mouseDown(with event: NSEvent) {
        onActivate?()
    }
}
