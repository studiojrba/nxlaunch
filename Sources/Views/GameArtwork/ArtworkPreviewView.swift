import AppKit
import QuartzCore
import UniformTypeIdentifiers

/// Fixed-size artwork preview with Custom/Automatic badge, pixel dimensions, explicit loading /
/// empty / error states (no layout shifts), click-to-choose, and image-file drag & drop.
final class ArtworkPreviewView: NSView, HoverResettable {
    enum State {
        case loading
        case empty(String)
        case image(NSImage, pixelSizeText: String?, isCustom: Bool)
        case error(String)
    }

    static let acceptedTypes: [UTType] = [.png, .jpeg, .webP, .heic, .tiff, .icns]

    var onDropFile: ((URL) -> Void)?
    var onActivate: (() -> Void)?

    private let imageView = NSImageView()
    private let badgeLabel = NSTextField(labelWithString: "")
    private let sizeLabel = NSTextField(labelWithString: "")
    private let messageLabel = NSTextField(wrappingLabelWithString: "")
    private let spinner = NSProgressIndicator()
    private var trackingAreaRef: NSTrackingArea?
    private var scaledConstraints: [ScaledConstraint] = []
    private var isHovered = false
    private var isDropTargeted = false
    private var uiScale: CGFloat = 1.0
    private(set) var currentStateDescription = "loading"

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setup()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setup() {
        wantsLayer = true
        layer?.cornerRadius = 16
        layer?.cornerCurve = .continuous
        layer?.backgroundColor = NSColor(white: 1.0, alpha: 0.04).cgColor
        layer?.borderWidth = 2
        translatesAutoresizingMaskIntoConstraints = false
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        registerForDraggedTypes([.fileURL])

        imageView.imageScaling = .scaleProportionallyUpOrDown
        imageView.unregisterDraggedTypes()
        imageView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(imageView)

        for label in [badgeLabel, sizeLabel] {
            label.wantsLayer = true
            label.alignment = .center
            label.textColor = Theme.nxWhite
            label.layer?.cornerCurve = .continuous
            label.translatesAutoresizingMaskIntoConstraints = false
            addSubview(label)
        }
        badgeLabel.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.62).cgColor
        sizeLabel.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.62).cgColor

        messageLabel.alignment = .center
        messageLabel.textColor = Theme.mutedText
        messageLabel.isSelectable = false
        messageLabel.translatesAutoresizingMaskIntoConstraints = false
        addSubview(messageLabel)

        spinner.style = .spinning
        spinner.controlSize = .regular
        spinner.isDisplayedWhenStopped = false
        spinner.translatesAutoresizingMaskIntoConstraints = false
        addSubview(spinner)

        scaledConstraints = [
            ScaledConstraint(imageView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 18), 18),
            ScaledConstraint(imageView.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -18), -18),
            ScaledConstraint(imageView.topAnchor.constraint(equalTo: topAnchor, constant: 18), 18),
            ScaledConstraint(imageView.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -18), -18),
            ScaledConstraint(badgeLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12), 12),
            ScaledConstraint(badgeLabel.topAnchor.constraint(equalTo: topAnchor, constant: 12), 12),
            ScaledConstraint(sizeLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12), -12),
            ScaledConstraint(sizeLabel.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -12), -12),
            ScaledConstraint(widthAnchor.constraint(equalToConstant: 420), 420),
            ScaledConstraint(heightAnchor.constraint(equalToConstant: 420), 420),
        ]
        NSLayoutConstraint.activate(scaledConstraints.map(\.constraint))
        NSLayoutConstraint.activate([
            messageLabel.centerXAnchor.constraint(equalTo: centerXAnchor),
            messageLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
            messageLabel.widthAnchor.constraint(lessThanOrEqualTo: widthAnchor, multiplier: 0.8),
            spinner.centerXAnchor.constraint(equalTo: centerXAnchor),
            spinner.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
        updateScale(1.0)
        apply(.loading)
    }

    func updateScale(_ scale: CGFloat) {
        uiScale = scale
        layer?.cornerRadius = round(16 * scale)
        scaledConstraints.forEach { $0.apply(scale: scale) }
        for label in [badgeLabel, sizeLabel] {
            label.font = .systemFont(ofSize: round(13 * scale), weight: .semibold)
            label.layer?.cornerRadius = round(6 * scale)
        }
        messageLabel.font = .systemFont(ofSize: round(16 * scale), weight: .medium)
        messageLabel.preferredMaxLayoutWidth = round(420 * scale * 0.8)
        applyChrome()
    }

    func apply(_ state: State) {
        switch state {
        case .loading:
            currentStateDescription = "loading"
            imageView.image = nil
            setMessage(nil)
            setBadges(badge: nil, size: nil)
            spinner.startAnimation(nil)
        case let .empty(message):
            currentStateDescription = "empty"
            spinner.stopAnimation(nil)
            imageView.image = nil
            setMessage(message)
            setBadges(badge: "Automatic", size: nil)
        case let .image(image, sizeText, isCustom):
            currentStateDescription = isCustom ? "custom" : "automatic"
            spinner.stopAnimation(nil)
            setMessage(nil)
            imageView.image = image
            setBadges(badge: isCustom ? "Custom" : "Automatic", size: sizeText)
            imageView.alphaValue = 0
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.16
                ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
                imageView.animator().alphaValue = 1
            }
        case let .error(message):
            currentStateDescription = "error"
            spinner.stopAnimation(nil)
            imageView.image = nil
            setMessage(message)
            setBadges(badge: nil, size: nil)
        }
    }

    var badgeText: String {
        badgeLabel.isHidden ? "" : badgeLabel.stringValue.trimmingCharacters(in: .whitespaces)
    }

    var sizeText: String {
        sizeLabel.isHidden ? "" : sizeLabel.stringValue.trimmingCharacters(in: .whitespaces)
    }

    private func setMessage(_ message: String?) {
        messageLabel.stringValue = message ?? ""
        messageLabel.isHidden = message == nil
    }

    private func setBadges(badge: String?, size: String?) {
        badgeLabel.stringValue = badge.map { "  \($0)  " } ?? ""
        badgeLabel.isHidden = badge == nil
        if badge == "Custom" {
            badgeLabel.layer?.backgroundColor = Theme.nxWhite.withAlphaComponent(0.92).cgColor
            badgeLabel.textColor = Theme.background
        } else {
            badgeLabel.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.62).cgColor
            badgeLabel.textColor = Theme.nxWhite
        }
        sizeLabel.stringValue = size.map { "  \($0)  " } ?? ""
        sizeLabel.isHidden = size == nil
    }

    private func applyChrome() {
        let border: NSColor = if isDropTargeted {
            Theme.nxWhite
        } else if isHovered {
            Theme.nxWhite.withAlphaComponent(0.55)
        } else {
            Theme.subtleBorder
        }
        layer?.borderColor = border.cgColor
        layer?.borderWidth = max(1.5, round((isDropTargeted ? 3 : 2) * uiScale))
    }

    // MARK: - Mouse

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
        applyChrome()
    }

    override func mouseExited(with event: NSEvent) {
        clearHoverState()
    }

    func clearHoverState() {
        guard isHovered else { return }
        isHovered = false
        applyChrome()
    }

    override func mouseDown(with event: NSEvent) {
        onActivate?()
    }

    // MARK: - Drag & Drop

    static func acceptedImageURL(from pasteboard: NSPasteboard) -> URL? {
        let urls = pasteboard.readObjects(
            forClasses: [NSURL.self],
            options: [.urlReadingFileURLsOnly: true]
        ) as? [URL]
        return urls?.first { isAcceptedImageFile($0) }
    }

    static func isAcceptedImageFile(_ url: URL) -> Bool {
        guard let type = UTType(filenameExtension: url.pathExtension.lowercased()) else { return false }
        return acceptedTypes.contains { type.conforms(to: $0) }
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard Self.acceptedImageURL(from: sender.draggingPasteboard) != nil else { return [] }
        isDropTargeted = true
        applyChrome()
        return .copy
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        isDropTargeted = false
        applyChrome()
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        isDropTargeted = false
        applyChrome()
        guard let url = Self.acceptedImageURL(from: sender.draggingPasteboard) else { return false }
        onDropFile?(url)
        return true
    }
}
