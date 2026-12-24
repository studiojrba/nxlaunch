import AppKit
import QuartzCore

final class HeroDetailsView: NSView {
    private let mainStack = NSStackView()
    private let titleLabel = NSTextField(wrappingLabelWithString: "")
    private let logoView = NSImageView()
    private var logoWidthConstraint: NSLayoutConstraint?
    private var logoHeightConstraint: NSLayoutConstraint?
    private let chipsStack = NSStackView()
    private let actionsStack = NSStackView()
    private let playButton = HeroActionButton(title: "Play", symbol: "play.fill")
    private let optionsButton = HeroActionButton(title: nil, symbol: "slider.horizontal.3")
    private let statsStack = NSStackView()
    private let descriptionContainer = NSView()
    private let descriptionLabel = NSTextField(wrappingLabelWithString: "")
    private let moreButton = HeroTextLinkButton()
    private let screenshotsStack = NSStackView()
    private var screenshotTiles: [HeroScreenshotTileView] = []
    private var currentScreenshotCount = 0
    private var lastChipTexts: [String] = []
    private var lastStatItems: [(symbol: String, text: String)] = []
    private var lastDescriptionText = ""
    private var currentScale: CGFloat = 1.0
    private var titleMaxWidthConstraint: NSLayoutConstraint?
    private var descMaxWidthConstraint: NSLayoutConstraint?
    private var descPrefWidthConstraint: NSLayoutConstraint?
    private var descMinHeightConstraint: NSLayoutConstraint?
    private var descMaxHeightConstraint: NSLayoutConstraint?
    private var descPrefHeightConstraint: NSLayoutConstraint?
    private var descBottomConstraint: NSLayoutConstraint?
    private(set) var hasReadMore = false
    var statsStackFrame: NSRect {
        statsStack.frame
    }

    var onPlay: (() -> Void)?
    var onOptions: (() -> Void)?
    var onOpenDescription: (() -> Void)?
    var onOpenScreenshot: ((Int) -> Void)?

    var isOptionsButtonVisible: Bool {
        !optionsButton.isHidden
    }

    func setIsActiveGame(_ active: Bool) {
        playButton.setTitle(active ? "Resume" : "Play")
        let hidden = actionsStack.isHidden
        optionsButton.isHidden = hidden || active
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setup()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private static func makeTextShadow() -> NSShadow {
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.78)
        shadow.shadowOffset = NSSize(width: 0, height: -1.5)
        shadow.shadowBlurRadius = 6
        return shadow
    }

    private func setup() {
        wantsLayer = true
        translatesAutoresizingMaskIntoConstraints = false

        titleLabel.font = .systemFont(ofSize: 42, weight: .bold)
        titleLabel.textColor = Theme.nxWhite
        titleLabel.isSelectable = false
        titleLabel.maximumNumberOfLines = 1
        titleLabel.usesSingleLineMode = true
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.shadow = Self.makeTextShadow()
        titleLabel.translatesAutoresizingMaskIntoConstraints = false

        logoView.imageScaling = .scaleProportionallyUpOrDown
        logoView.imageAlignment = .alignLeft
        logoView.wantsLayer = true
        logoView.shadow = Self.makeTextShadow()
        logoView.isHidden = true
        logoView.translatesAutoresizingMaskIntoConstraints = false
        let logoWidth = logoView.widthAnchor.constraint(equalToConstant: 0)
        let logoHeight = logoView.heightAnchor.constraint(equalToConstant: 0)
        logoWidthConstraint = logoWidth
        logoHeightConstraint = logoHeight
        NSLayoutConstraint.activate([logoWidth, logoHeight])

        chipsStack.orientation = .horizontal
        chipsStack.alignment = .centerY
        chipsStack.spacing = 10
        chipsStack.setHuggingPriority(.required, for: .horizontal)
        chipsStack.translatesAutoresizingMaskIntoConstraints = false

        playButton.onActivate = { [weak self] in self?.onPlay?() }
        optionsButton.onActivate = { [weak self] in self?.onOptions?() }
        moreButton.onActivate = { [weak self] in self?.onOpenDescription?() }
        moreButton.isHidden = true

        statsStack.orientation = .horizontal
        statsStack.alignment = .centerY
        statsStack.spacing = 10
        statsStack.setHuggingPriority(.required, for: .horizontal)
        statsStack.setContentHuggingPriority(.required, for: .vertical)
        statsStack.setContentHuggingPriority(.required, for: .horizontal)
        statsStack.setContentCompressionResistancePriority(.required, for: .vertical)
        statsStack.setContentCompressionResistancePriority(.required, for: .horizontal)
        statsStack.translatesAutoresizingMaskIntoConstraints = false
        statsStack.isHidden = true

        actionsStack.orientation = .horizontal
        actionsStack.alignment = .centerY
        actionsStack.spacing = 12
        actionsStack.setHuggingPriority(.required, for: .horizontal)
        actionsStack.setContentHuggingPriority(.required, for: .vertical)
        actionsStack.setContentHuggingPriority(.required, for: .horizontal)
        actionsStack.setContentCompressionResistancePriority(.required, for: .vertical)
        actionsStack.setContentCompressionResistancePriority(.required, for: .horizontal)
        actionsStack.translatesAutoresizingMaskIntoConstraints = false
        actionsStack.addArrangedSubview(playButton)
        actionsStack.addArrangedSubview(optionsButton)
        actionsStack.addArrangedSubview(statsStack)
        actionsStack.setCustomSpacing(22, after: optionsButton)

        descriptionContainer.translatesAutoresizingMaskIntoConstraints = false

        descriptionLabel.font = .systemFont(ofSize: 22, weight: .regular)
        descriptionLabel.textColor = Theme.nxWhite.withAlphaComponent(0.92)
        descriptionLabel.isSelectable = false
        descriptionLabel.maximumNumberOfLines = 4
        descriptionLabel.lineBreakMode = .byWordWrapping
        descriptionLabel.usesSingleLineMode = false
        descriptionLabel.cell?.wraps = true
        descriptionLabel.cell?.truncatesLastVisibleLine = true
        descriptionLabel.shadow = Self.makeTextShadow()
        descriptionLabel.translatesAutoresizingMaskIntoConstraints = false

        descriptionContainer.addSubview(descriptionLabel)
        descriptionContainer.addSubview(moreButton)

        let descHeight = descriptionContainer.heightAnchor.constraint(equalToConstant: 184)
        descHeight.priority = NSLayoutConstraint.Priority(740)
        let descMaxW = descriptionContainer.widthAnchor.constraint(lessThanOrEqualToConstant: 1080)
        let descMinH = descriptionContainer.heightAnchor.constraint(greaterThanOrEqualToConstant: 88)
        let descMaxH = descriptionContainer.heightAnchor.constraint(lessThanOrEqualToConstant: 184)
        let descBot = descriptionLabel.bottomAnchor.constraint(
            lessThanOrEqualTo: descriptionContainer.bottomAnchor, constant: -36
        )
        descMaxWidthConstraint = descMaxW
        descMinHeightConstraint = descMinH
        descMaxHeightConstraint = descMaxH
        descPrefHeightConstraint = descHeight
        descBottomConstraint = descBot

        NSLayoutConstraint.activate([
            descMaxW,
            descMinH,
            descMaxH,
            descHeight,

            descriptionLabel.leadingAnchor.constraint(equalTo: descriptionContainer.leadingAnchor),
            descriptionLabel.trailingAnchor.constraint(equalTo: descriptionContainer.trailingAnchor),
            descriptionLabel.topAnchor.constraint(equalTo: descriptionContainer.topAnchor),
            descBot,

            moreButton.leadingAnchor.constraint(equalTo: descriptionContainer.leadingAnchor),
            moreButton.bottomAnchor.constraint(equalTo: descriptionContainer.bottomAnchor),
        ])

        screenshotsStack.orientation = .horizontal
        screenshotsStack.alignment = .centerY
        screenshotsStack.spacing = 12
        screenshotsStack.translatesAutoresizingMaskIntoConstraints = false

        for idx in 0 ..< 5 {
            let tile = HeroScreenshotTileView()
            tile.isHidden = true
            tile.onActivate = { [weak self] in
                self?.onOpenScreenshot?(idx)
            }
            screenshotTiles.append(tile)
            screenshotsStack.addArrangedSubview(tile)
        }

        mainStack.orientation = .vertical
        mainStack.alignment = .leading
        mainStack.spacing = 12
        mainStack.setHuggingPriority(.required, for: .vertical)
        mainStack.translatesAutoresizingMaskIntoConstraints = false
        mainStack.addArrangedSubview(logoView)
        mainStack.addArrangedSubview(titleLabel)
        mainStack.addArrangedSubview(chipsStack)
        mainStack.addArrangedSubview(actionsStack)
        mainStack.addArrangedSubview(descriptionContainer)
        mainStack.addArrangedSubview(screenshotsStack)
        mainStack.setCustomSpacing(14, after: chipsStack)
        mainStack.setCustomSpacing(16, after: actionsStack)
        mainStack.setCustomSpacing(18, after: descriptionContainer)

        addSubview(mainStack)

        let descPrefWidth = descriptionContainer.widthAnchor.constraint(equalToConstant: 1080)
        descPrefWidth.priority = .defaultHigh
        descPrefWidthConstraint = descPrefWidth

        let titleMaxWidth = titleLabel.widthAnchor.constraint(lessThanOrEqualToConstant: 1120)
        titleMaxWidthConstraint = titleMaxWidth

        let mainBottom = mainStack.bottomAnchor.constraint(equalTo: bottomAnchor)
        mainBottom.priority = NSLayoutConstraint.Priority(745)

        NSLayoutConstraint.activate([
            mainStack.leadingAnchor.constraint(equalTo: leadingAnchor),
            mainStack.topAnchor.constraint(equalTo: topAnchor),
            mainStack.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor),
            mainBottom,

            titleMaxWidth,
            descPrefWidth,
        ])
    }

    func updateLayout(for viewportSize: CGSize) {
        let scale = UIScale.factor(for: viewportSize)
        guard abs(scale - currentScale) > 0.01 else { return }
        currentScale = scale

        titleLabel.font = .systemFont(ofSize: round(42 * scale), weight: .bold)
        titleMaxWidthConstraint?.constant = round(1120 * scale)
        updateLogoSize()
        chipsStack.spacing = round(10 * scale)
        statsStack.spacing = round(10 * scale)
        actionsStack.spacing = round(12 * scale)
        actionsStack.setCustomSpacing(round(22 * scale), after: optionsButton)
        screenshotsStack.spacing = round(12 * scale)
        mainStack.spacing = round(12 * scale)
        mainStack.setCustomSpacing(round(14 * scale), after: chipsStack)
        mainStack.setCustomSpacing(round(16 * scale), after: actionsStack)
        mainStack.setCustomSpacing(round(18 * scale), after: descriptionContainer)

        descMaxWidthConstraint?.constant = round(1080 * scale)
        descPrefWidthConstraint?.constant = round(1080 * scale)
        descMinHeightConstraint?.constant = round(88 * scale)
        descMaxHeightConstraint?.constant = round(184 * scale)
        descPrefHeightConstraint?.constant = round(184 * scale)
        descBottomConstraint?.constant = -round(36 * scale)

        playButton.updateScale(scale)
        optionsButton.updateScale(scale)
        moreButton.updateScale(scale)
        for tile in screenshotTiles {
            tile.updateScale(scale)
        }
        rebuildChips(lastChipTexts)
        rebuildStatChips(lastStatItems)
        applyDescription(lastDescriptionText)
    }

    private func rebuildChips(_ texts: [String]) {
        for view in chipsStack.arrangedSubviews {
            chipsStack.removeArrangedSubview(view)
            view.removeFromSuperview()
        }
        for text in texts {
            chipsStack.addArrangedSubview(HeroChipBuilder.makeChip(text, scale: currentScale))
        }
        chipsStack.isHidden = texts.isEmpty
    }

    private func rebuildStatChips(_ items: [(symbol: String, text: String)]) {
        for view in statsStack.arrangedSubviews {
            statsStack.removeArrangedSubview(view)
            view.removeFromSuperview()
        }
        for item in items {
            statsStack.addArrangedSubview(
                HeroChipBuilder.makeStatChip(symbol: item.symbol, text: item.text, scale: currentScale)
            )
        }
        statsStack.isHidden = items.isEmpty
    }

    private func applyDescription(_ desc: String) {
        if desc.isEmpty {
            descriptionLabel.stringValue = ""
            descriptionLabel.isHidden = true
            hasReadMore = false
            moreButton.isHidden = true
            return
        }
        let scale = currentScale
        let style = NSMutableParagraphStyle()
        style.lineSpacing = round(5 * scale)
        style.paragraphSpacing = round(10 * scale)
        style.lineBreakMode = .byWordWrapping
        let font = NSFont.systemFont(ofSize: round(22 * scale), weight: .regular)
        let attrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: Theme.nxWhite.withAlphaComponent(0.92),
            .paragraphStyle: style,
            .shadow: Self.makeTextShadow(),
        ]
        let attrStr = NSAttributedString(string: desc, attributes: attrs)
        descriptionLabel.attributedStringValue = attrStr
        descriptionLabel.isHidden = false

        let scaledMax = round(1080 * scale)
        let maxWidth = max(round(480 * scale), min(scaledMax, bounds.width > 0 ? bounds.width : round(1040 * scale)))
        let measuredHeight = attrStr.boundingRect(
            with: NSSize(width: maxWidth, height: 2000 * scale),
            options: [.usesLineFragmentOrigin, .usesFontLeading]
        ).height
        hasReadMore = measuredHeight > round(136 * scale)
        moreButton.isHidden = !hasReadMore
    }

    func configure(
        title: String,
        metadata: GameMetadata?,
        fallbackSubtitle: String?,
        lastPlayedText: String?,
        playTimeText: String? = nil,
        showActions: Bool = true,
        transitionDirection: CGFloat = 0
    ) {
        let titleChanged = titleLabel.stringValue != title
        titleLabel.stringValue = title
        titleLabel.isHidden = isShowingLogo
        if titleChanged {
            setLogo(nil)
        }
        actionsStack.isHidden = !showActions
        optionsButton.isHidden = !showActions

        let chips = metadata?.metadataChips ?? (fallbackSubtitle.map { [$0] } ?? [])
        let filteredChips = chips.filter { !$0.isEmpty }
        if filteredChips != lastChipTexts {
            lastChipTexts = filteredChips
            rebuildChips(filteredChips)
        }

        var statItems: [(symbol: String, text: String)] = []
        if let lastPlayedText, !lastPlayedText.isEmpty {
            statItems.append(("clock.arrow.circlepath", lastPlayedText))
        }
        if let playTimeText, !playTimeText.isEmpty {
            statItems.append(("hourglass", playTimeText))
        }
        let statsChanged = statItems.count != lastStatItems.count ||
            zip(statItems, lastStatItems).contains { $0.symbol != $1.symbol || $0.text != $1.text }
        if statsChanged {
            lastStatItems = statItems
            rebuildStatChips(statItems)
        }

        let desc = metadata?.cleanDescription ?? ""
        lastDescriptionText = desc
        applyDescription(desc)

        if titleChanged, transitionDirection != 0 {
            animateTextTransition(direction: transitionDirection)
        }
    }

    /// Shows a transparent title logo in place of the text title; `nil` falls back to the text title.
    func setLogo(_ image: NSImage?) {
        guard logoView.image !== image else { return }
        logoView.image = image
        logoView.setAccessibilityLabel(image == nil ? nil : titleLabel.stringValue)
        logoView.isHidden = image == nil
        titleLabel.isHidden = image != nil
        updateLogoSize()
    }

    var isShowingLogo: Bool {
        !logoView.isHidden && logoView.image != nil
    }

    var displayedTitle: String {
        titleLabel.stringValue
    }

    /// Fits the logo within a `UIScale`-adjusted box while preserving its aspect ratio.
    private func updateLogoSize() {
        guard let size = logoView.image?.size, size.width > 0, size.height > 0 else {
            logoWidthConstraint?.constant = 0
            logoHeightConstraint?.constant = 0
            return
        }
        let maxWidth = round(560 * currentScale)
        let maxHeight = round(150 * currentScale)
        let fit = min(maxWidth / size.width, maxHeight / size.height)
        logoWidthConstraint?.constant = round(size.width * fit)
        logoHeightConstraint?.constant = round(size.height * fit)
    }

    private func animateTextTransition(direction: CGFloat) {
        let offset = direction * 12
        let layers = [titleLabel.layer, logoView.layer, chipsStack.layer, statsStack.layer, descriptionContainer.layer]
            .compactMap { $0 }
        let timing = CAMediaTimingFunction(controlPoints: 0.22, 1.0, 0.36, 1.0)
        for layer in layers {
            let slide = CABasicAnimation(keyPath: "transform.translation.x")
            slide.fromValue = offset
            slide.toValue = 0
            slide.duration = 0.22
            slide.timingFunction = timing
            layer.add(slide, forKey: "heroSlide")

            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = 0.35
            fade.toValue = 1.0
            fade.duration = 0.22
            fade.timingFunction = timing
            layer.add(fade, forKey: "heroFade")
        }
    }

    func setFocusedAction(_ index: Int?) {
        playButton.setFocused(index == 0)
        optionsButton.setFocused(index == 1 && !optionsButton.isHidden)
    }

    func setFocusedReadMore(_ focused: Bool) {
        moreButton.setFocused(focused && hasReadMore)
    }

    func setFocusedScreenshot(_ index: Int?) {
        for (i, tile) in screenshotTiles.enumerated() {
            tile.setFocused(index == i && i < currentScreenshotCount)
        }
    }

    func setScreenshots(_ images: [NSImage], totalCount: Int) {
        currentScreenshotCount = min(images.count, screenshotTiles.count)
        var newlyRevealedTiles: [HeroScreenshotTileView] = []
        for (i, tile) in screenshotTiles.enumerated() {
            if i < currentScreenshotCount {
                let wasHidden = tile.isHidden
                tile.setImage(images[i])
                tile.setExtraCount(i == screenshotTiles.count - 1 ? max(0, totalCount - screenshotTiles.count) : 0)
                if wasHidden {
                    tile.alphaValue = 0
                    tile.isHidden = false
                    newlyRevealedTiles.append(tile)
                } else {
                    tile.alphaValue = 1
                }
            } else {
                tile.alphaValue = 0
                tile.setImage(nil)
                tile.setExtraCount(0)
                tile.setFocused(false)
                tile.isHidden = true
            }
        }
        screenshotsStack.isHidden = currentScreenshotCount == 0
        if !newlyRevealedTiles.isEmpty {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.18
                ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.22, 1.0, 0.36, 1.0)
                for tile in newlyRevealedTiles {
                    tile.animator().alphaValue = 1
                }
            }
        }
    }

    func clearImages() {
        currentScreenshotCount = 0
        for tile in screenshotTiles {
            tile.alphaValue = 0
            tile.setImage(nil)
            tile.setExtraCount(0)
            tile.setFocused(false)
            tile.isHidden = true
        }
        screenshotsStack.isHidden = true
    }
}
