import AppKit
import QuartzCore

final class GameCardView: NSView, HoverResettable {
    private static let highlightBorderWidth: CGFloat = 4.0

    let entry: GameEntry
    private let cardBox = NSView()
    private let borderContainerLayer = CALayer()
    private let borderMaskLayer = CALayer()
    private let borderGradientLayer = CAGradientLayer()
    private let imageView = NSImageView()
    private let activeBadge = NSView()
    private let activeBadgeStack = NSStackView()
    private let activeBadgeDot = NSView()
    private let activeBadgeLabel = NSTextField(labelWithString: "")
    private var activeBadgeDotWidthConstraint: NSLayoutConstraint?
    private var activeBadgeDotHeightConstraint: NSLayoutConstraint?
    private var activeBadgeLeadingConstraint: NSLayoutConstraint?
    private var activeBadgeTrailingConstraint: NSLayoutConstraint?
    private let titleClipView = NSView()
    private let titleLabel = NSTextField(labelWithString: "")
    private var isSelected = false
    private var isHovered = false
    private var shelfLift = false
    private var heroZoom = false
    private var useNeutralBorder = false
    private var uiScale: CGFloat = 1.0
    private var trackingAreaRef: NSTrackingArea?
    private var cachedBorderColor: NSColor?
    private var cachedAverageColor: NSColor?
    private var iconLoadTask: Task<Void, Never>?
    var onSelect: (() -> Void)?
    var onActivate: (() -> Void)?
    var onOptions: (() -> Void)?
    var onIconLoaded: (() -> Void)?

    var currentImage: NSImage? {
        imageView.image
    }

    var isActiveBadgeVisible: Bool {
        !activeBadge.isHidden
    }

    init(entry: GameEntry) {
        self.entry = entry
        super.init(frame: .zero)
        setup()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        iconLoadTask?.cancel()
    }

    private func setup() {
        wantsLayer = true

        cardBox.wantsLayer = true
        cardBox.layer?.backgroundColor = NSColor.clear.cgColor
        cardBox.layer?.cornerCurve = .continuous
        cardBox.layer?.masksToBounds = true

        borderMaskLayer.backgroundColor = nil
        borderMaskLayer.borderWidth = Self.highlightBorderWidth
        borderMaskLayer.borderColor = NSColor.white.cgColor
        borderMaskLayer.cornerCurve = .continuous

        borderGradientLayer.type = .conic
        borderGradientLayer.startPoint = CGPoint(x: 0.5, y: 0.5)
        borderGradientLayer.endPoint = CGPoint(x: 0.5, y: 1.0)
        borderGradientLayer.locations = [0.0, 0.125, 0.25, 0.375, 0.5, 0.625, 0.75, 0.875, 1.0]

        borderContainerLayer.opacity = 0
        borderContainerLayer.mask = borderMaskLayer
        borderContainerLayer.addSublayer(borderGradientLayer)

        imageView.wantsLayer = true
        imageView.imageScaling = .scaleProportionallyUpOrDown
        imageView.layer?.cornerCurve = .continuous
        imageView.layer?.masksToBounds = true
        cardBox.addSubview(imageView)
        cardBox.layer?.addSublayer(borderContainerLayer)

        activeBadge.wantsLayer = true
        activeBadge.layer?.backgroundColor = Theme.surface.withAlphaComponent(0.92).cgColor
        activeBadge.layer?.cornerRadius = 12
        activeBadge.layer?.cornerCurve = .continuous
        activeBadge.layer?.borderWidth = 1
        activeBadge.layer?.borderColor = Theme.subtleBorder.cgColor
        activeBadge.isHidden = true

        activeBadgeDot.wantsLayer = true
        activeBadgeDot.layer?.cornerRadius = 4
        activeBadgeDot.translatesAutoresizingMaskIntoConstraints = false

        activeBadgeLabel.font = .systemFont(ofSize: 12, weight: .bold)
        activeBadgeLabel.textColor = Theme.nxWhite
        activeBadgeLabel.alignment = .center
        activeBadgeLabel.translatesAutoresizingMaskIntoConstraints = false

        activeBadgeStack.orientation = .horizontal
        activeBadgeStack.spacing = 6
        activeBadgeStack.alignment = .centerY
        activeBadgeStack.translatesAutoresizingMaskIntoConstraints = false
        activeBadgeStack.addArrangedSubview(activeBadgeDot)
        activeBadgeStack.addArrangedSubview(activeBadgeLabel)
        activeBadge.addSubview(activeBadgeStack)

        let dotW = activeBadgeDot.widthAnchor.constraint(equalToConstant: 8)
        let dotH = activeBadgeDot.heightAnchor.constraint(equalToConstant: 8)
        let badgeLeading = activeBadgeStack.leadingAnchor.constraint(equalTo: activeBadge.leadingAnchor, constant: 10)
        let badgeTrailing = activeBadgeStack.trailingAnchor.constraint(equalTo: activeBadge.trailingAnchor, constant: -10)
        activeBadgeDotWidthConstraint = dotW
        activeBadgeDotHeightConstraint = dotH
        activeBadgeLeadingConstraint = badgeLeading
        activeBadgeTrailingConstraint = badgeTrailing

        NSLayoutConstraint.activate([
            dotW,
            dotH,
            badgeLeading,
            badgeTrailing,
            activeBadgeStack.centerYAnchor.constraint(equalTo: activeBadge.centerYAnchor),
        ])
        cardBox.addSubview(activeBadge)
        addSubview(cardBox)

        titleClipView.wantsLayer = true
        titleClipView.layer?.masksToBounds = true
        titleClipView.layer?.opacity = 0
        addSubview(titleClipView)

        titleLabel.wantsLayer = true
        titleLabel.stringValue = entry.title
        titleLabel.font = .systemFont(ofSize: 21, weight: .semibold)
        titleLabel.textColor = Theme.nxWhite
        titleLabel.alignment = .center
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.maximumNumberOfLines = 1
        titleClipView.addSubview(titleLabel)

        loadIcon()
    }

    private var selectedScale: CGFloat {
        if heroZoom {
            return 1.50
        }
        return shelfLift ? 1.12 : 1.07
    }

    func updateScale(_ scale: CGFloat) {
        guard abs(scale - uiScale) > 0.01 else { return }
        uiScale = scale
        needsLayout = true
    }

    override func layout() {
        super.layout()
        let scale = uiScale
        let maxScale: CGFloat = heroZoom ? 1.12 : selectedScale
        let baseSize = max(48 * scale, min(bounds.width / maxScale, bounds.height / maxScale))
        let fontSize = min(round(24 * scale), max(round(15 * scale), round(baseSize * 0.115)))
        let titleH = ceil(fontSize * 1.35)
        let minGap = max(round(12 * scale), round(baseSize * 0.065))
        let iconSize = max(
            48 * scale, floor(min(bounds.width / maxScale, (bounds.height - titleH - minGap) / maxScale))
        )
        let scaleExpand = ceil(iconSize * (maxScale - 1) / 2)
        let boxX = floor((bounds.width - iconSize) / 2)
        let boxY = titleH + minGap + scaleExpand

        // CALayer borders draw inward, so inset by border width + equal padding
        let borderWidth = min(5.0 * scale, max(2.5 * scale, round(iconSize * 0.022 * 2) / 2))
        let inset = borderWidth * 2
        let imageSize = max(0, iconSize - inset * 2)
        // Match nxCompile's 185.4 / 824 = 0.225 squircle ratio with concentric outer ring corners
        let imageRadius = imageSize * 0.225
        let outerRadius = imageRadius + inset
        // Oversize by sqrt(2) so 360-degree rotation never exposes corners
        let diag = ceil(iconSize * 1.45)

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        titleLabel.font = .systemFont(ofSize: fontSize, weight: .semibold)
        cardBox.frame = NSRect(x: boxX, y: boxY, width: iconSize, height: iconSize)
        cardBox.layer?.cornerRadius = outerRadius
        imageView.frame = cardBox.bounds.insetBy(dx: inset, dy: inset)
        imageView.layer?.cornerRadius = imageRadius
        borderContainerLayer.frame = cardBox.bounds
        borderMaskLayer.frame = cardBox.bounds
        borderMaskLayer.borderWidth = borderWidth
        borderMaskLayer.cornerRadius = outerRadius
        borderGradientLayer.bounds = CGRect(x: 0, y: 0, width: diag, height: diag)
        borderGradientLayer.position = CGPoint(x: cardBox.bounds.midX, y: cardBox.bounds.midY)
        titleClipView.isHidden = heroZoom
        titleClipView.frame = NSRect(x: 4, y: 0, width: max(0, bounds.width - 8), height: titleH)
        let imgFrame = imageView.frame
        let badgeFontSize = min(round(20 * scale), max(round(10.5 * scale), round(iconSize * 0.062)))
        let dotSize = max(round(7 * scale), round(badgeFontSize * 0.65))
        let badgeHPad = max(round(8 * scale), round(badgeFontSize * 0.85))
        activeBadgeLabel.font = .systemFont(ofSize: badgeFontSize, weight: .bold)
        activeBadgeStack.spacing = max(round(5 * scale), round(badgeFontSize * 0.45))
        activeBadgeDotWidthConstraint?.constant = dotSize
        activeBadgeDotHeightConstraint?.constant = dotSize
        activeBadgeDot.layer?.cornerRadius = dotSize / 2
        activeBadgeLeadingConstraint?.constant = badgeHPad
        activeBadgeTrailingConstraint?.constant = -badgeHPad
        let badgeH = ceil(badgeFontSize * 1.35) + max(round(8 * scale), round(badgeFontSize * 0.65))
        let contentW = ceil(activeBadgeStack.fittingSize.width)
        let badgeW = min(max(0, imgFrame.width - 16 * scale), contentW + badgeHPad * 2)
        activeBadge.layer?.cornerRadius = badgeH / 2
        activeBadge.frame = NSRect(
            x: floor(imgFrame.midX - badgeW / 2),
            y: imgFrame.minY + max(round(8 * scale), round(iconSize * 0.05)),
            width: badgeW,
            height: badgeH
        )
        CATransaction.commit()

        TitleMarqueeAnimator.update(label: titleLabel, clipView: titleClipView, isSelected: isSelected)
        applySelectionTransform(animated: false)
    }

    func setSelected(_ selected: Bool, shelfLift: Bool = false, heroZoom: Bool = false, animated: Bool) {
        guard selected != isSelected || shelfLift != self.shelfLift || heroZoom != self.heroZoom else { return }
        let shelfChanged = shelfLift != self.shelfLift || heroZoom != self.heroZoom
        isSelected = selected
        self.shelfLift = shelfLift
        self.heroZoom = heroZoom
        layer?.zPosition = selected ? 10 : 0
        if shelfChanged {
            titleClipView.isHidden = heroZoom
            needsLayout = true
        }
        applySelectionTransform(animated: animated)
        TitleMarqueeAnimator.update(label: titleLabel, clipView: titleClipView, isSelected: isSelected)
    }

    func setUseNeutralBorder(_ neutral: Bool, animated: Bool) {
        guard neutral != useNeutralBorder else { return }
        useNeutralBorder = neutral
        if isSelected {
            applySelectionTransform(animated: animated)
        }
    }

    func setActiveBadge(running: Bool, paused: Bool) {
        guard running else {
            activeBadgeDot.layer?.setPulseAnimation(false)
            activeBadge.isHidden = true
            return
        }
        activeBadgeLabel.stringValue = paused ? "PAUSED" : "PLAYING"
        activeBadgeDot.layer?.backgroundColor = (paused ? Theme.lowBattery : Theme.chargingBattery).cgColor
        activeBadgeDot.layer?.setPulseAnimation(!paused)
        activeBadge.isHidden = false
        needsLayout = true
    }

    func restoreSelectionTransform(animated: Bool) {
        applySelectionTransform(animated: animated)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = trackingAreaRef {
            removeTrackingArea(existing)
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
        if !isSelected {
            applySelectionTransform(animated: true)
        }
    }

    override func mouseExited(with event: NSEvent) {
        clearHoverState()
    }

    func clearHoverState() {
        guard isHovered else { return }
        isHovered = false
        if !isSelected {
            applySelectionTransform(animated: true)
        }
    }

    override func mouseDown(with event: NSEvent) {
        onSelect?()
        if event.clickCount >= 2 {
            onActivate?()
        }
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        onSelect?()
        let menu = NSMenu()
        let launchItem = NSMenuItem(
            title: "Launch \(entry.title)", action: #selector(handleContextLaunch), keyEquivalent: ""
        )
        launchItem.target = self
        let optionsItem = NSMenuItem(
            title: "Game Options…", action: #selector(handleContextOptions), keyEquivalent: ""
        )
        optionsItem.target = self
        let revealItem = NSMenuItem(
            title: "Show in Finder", action: #selector(handleContextReveal), keyEquivalent: ""
        )
        revealItem.target = self
        menu.addItem(launchItem)
        menu.addItem(optionsItem)
        menu.addItem(revealItem)
        return menu
    }

    @objc private func handleContextLaunch() {
        onActivate?()
    }

    @objc private func handleContextOptions() {
        onOptions?()
    }

    @objc private func handleContextReveal() {
        NSWorkspace.shared.activateFileViewerSelecting([entry.appURL])
    }

    func pressIn() {
        GameCardAnimator.pressIn(cardBox: cardBox, isSelected: isSelected, shelfLift: shelfLift)
    }

    private func applySelectionTransform(animated: Bool) {
        GameCardAnimator.applySelectionTransform(
            targets: GameCardAnimator.SelectionTargets(
                cardLayer: layer,
                cardBoxLayer: cardBox.layer,
                cardBoxFrame: cardBox.frame,
                cornerRadius: cardBox.layer?.cornerRadius ?? 0,
                borderContainerLayer: borderContainerLayer,
                borderGradientLayer: borderGradientLayer,
                titleLayer: titleClipView.layer,
                titleLabel: titleLabel
            ),
            state: GameCardAnimator.SelectionState(
                isSelected: isSelected,
                isHovered: isHovered,
                selectedScale: selectedScale,
                shelfLift: shelfLift,
                useNeutralBorder: useNeutralBorder,
                cachedBorderColor: cachedBorderColor,
                animated: animated,
                uiScale: uiScale
            )
        )
    }

    /// Nudges the card briefly in the attempted direction when hitting a grid boundary.
    func bump(_ direction: NavDirection) {
        GameCardAnimator.bump(layer: layer, direction: direction)
    }

    func releaseIcon() {
        iconLoadTask?.cancel()
        iconLoadTask = nil
        imageView.image = nil
        imageView.layer?.backgroundColor = nil
        cachedBorderColor = nil
        cachedAverageColor = nil
    }

    /// Drops the decoded icon and colors and re-requests them (used after a custom icon is set or reset).
    func reloadIcon() {
        releaseIcon()
        loadIcon()
    }

    func loadIcon() {
        guard imageView.image == nil, iconLoadTask == nil else { return }
        let iconURL = entry.iconURL
        let appURL = entry.appURL

        iconLoadTask = Task { [weak self] in
            if let cached = await GameAssetStore.shared.cachedColors(for: appURL, iconURL: iconURL),
               let self,
               !Task.isCancelled
            {
                cachedAverageColor = cached.average
                cachedBorderColor = cached.primary
                if isSelected {
                    applySelectionTransform(animated: false)
                    onIconLoaded?()
                }
            }
            guard let loaded = await GameAssetStore.shared.assets(for: appURL, iconURL: iconURL),
                  let self,
                  !Task.isCancelled
            else { return }
            iconLoadTask = nil
            imageView.image = loaded.image
            imageView.layer?.backgroundColor =
                loaded.isNearSquare ? NSColor.clear.cgColor : Theme.surface.cgColor
            cachedAverageColor = loaded.averageColor
            cachedBorderColor = loaded.primaryColor
            imageView.alphaValue = 0
            NSAnimationContext.runAnimationGroup({ ctx in
                ctx.duration = 0.15
                ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
                self.imageView.animator().alphaValue = 1
            }, completionHandler: nil)
            if isSelected {
                applySelectionTransform(animated: false)
            }
            onIconLoaded?()
        }
    }

    var currentAverageColor: NSColor? {
        loadIcon()
        return cachedAverageColor
    }

    var currentAccentColor: NSColor? {
        loadIcon()
        return cachedBorderColor
    }

    var currentAccentColorIfLoaded: NSColor? {
        cachedBorderColor
    }

    var currentIconImage: NSImage? {
        loadIcon()
        return imageView.image
    }
}
