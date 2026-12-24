import AppKit
import QuartzCore

/// Console-style top-bar card shown when returning to nxLaunch while a game is running in the background.
final class ActiveGameBarView: NSView {
    enum FocusTarget {
        case none
        case resume
        case quit
    }

    var onResume: (() -> Void)?
    var onQuit: (() -> Void)?

    private(set) var focusedTarget: FocusTarget = .none

    private let iconView = NSImageView()
    private let dotView = NSView()
    private let statusLabel = NSTextField(labelWithString: "RUNNING")
    private let statusRow = NSStackView()
    private let titleLabel = NSTextField(labelWithString: "")
    private let textStack = NSStackView()
    private let resumeButton = ActiveBarPillButton(title: "Resume", symbol: "play.fill")
    private let quitButton = ActiveBarPillButton(title: "Quit", symbol: "xmark")
    private let buttonStack = NSStackView()
    private let rootStack = NSStackView()
    private var iconLoadTask: Task<Void, Never>?
    private var transitionToken = UUID()
    private var hasActiveGame = false
    private var isTemporarilySuppressed = false
    private var currentScale: CGFloat = 1.0
    private var iconWidthConstraint: NSLayoutConstraint?
    private var iconHeightConstraint: NSLayoutConstraint?
    private var dotWidthConstraint: NSLayoutConstraint?
    private var dotHeightConstraint: NSLayoutConstraint?
    private var rootLeadingConstraint: NSLayoutConstraint?
    private var rootTrailingConstraint: NSLayoutConstraint?
    private var rootTopConstraint: NSLayoutConstraint?
    private var rootBottomConstraint: NSLayoutConstraint?
    private var heightConstraint: NSLayoutConstraint?
    private var titleMaxWidthConstraint: NSLayoutConstraint?

    var isActiveVisible: Bool {
        !isHidden && !isTemporarilySuppressed && alphaValue > 0.01
    }

    /// Temporarily fades out the active game bar while the top-left profile pill expands into a notification.
    func setTemporarilyHidden(_ hidden: Bool) {
        guard isTemporarilySuppressed != hidden else { return }
        isTemporarilySuppressed = hidden
        guard hasActiveGame else { return }
        let targetAlpha: CGFloat = hidden ? 0 : 1
        if !hidden {
            isHidden = false
        }
        let token = UUID()
        transitionToken = token
        let timing = CAMediaTimingFunction(name: hidden ? .easeOut : .easeInEaseOut)
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = hidden ? 0.14 : 0.22
            ctx.timingFunction = timing
            animator().alphaValue = targetAlpha
        } completionHandler: { [weak self] in
            Task { @MainActor in
                guard let self, self.transitionToken == token else { return }
                if hidden || !self.hasActiveGame {
                    self.isHidden = true
                }
            }
        }
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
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
        translatesAutoresizingMaskIntoConstraints = false
        isHidden = true
        alphaValue = 0
        wantsLayer = true
        layer?.backgroundColor = Theme.surface.withAlphaComponent(0.95).cgColor
        layer?.cornerRadius = 26
        layer?.cornerCurve = .circular
        layer?.borderWidth = 2
        layer?.borderColor = Theme.subtleBorder.cgColor
        layer?.shadowColor = NSColor.black.cgColor
        layer?.shadowOpacity = 0.55
        layer?.shadowRadius = 14
        layer?.shadowOffset = CGSize(width: 0, height: -3)

        iconView.wantsLayer = true
        iconView.imageScaling = .scaleProportionallyUpOrDown
        iconView.layer?.cornerRadius = 12
        iconView.layer?.cornerCurve = .continuous
        iconView.layer?.borderWidth = 1
        iconView.layer?.borderColor = Theme.subtleBorder.cgColor
        iconView.layer?.masksToBounds = true
        iconView.translatesAutoresizingMaskIntoConstraints = false

        dotView.wantsLayer = true
        dotView.layer?.backgroundColor = Theme.chargingBattery.cgColor
        dotView.layer?.cornerRadius = 4.5
        dotView.translatesAutoresizingMaskIntoConstraints = false

        statusLabel.font = .systemFont(ofSize: 12, weight: .bold)
        statusLabel.textColor = Theme.mutedText

        statusRow.orientation = .horizontal
        statusRow.spacing = 6
        statusRow.alignment = .centerY
        statusRow.addArrangedSubview(dotView)
        statusRow.addArrangedSubview(statusLabel)

        titleLabel.font = .systemFont(ofSize: 17, weight: .semibold)
        titleLabel.textColor = Theme.nxWhite
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.maximumNumberOfLines = 1
        titleLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        textStack.orientation = .vertical
        textStack.spacing = 2
        textStack.alignment = .leading
        textStack.addArrangedSubview(statusRow)
        textStack.addArrangedSubview(titleLabel)

        resumeButton.onClick = { [weak self] in
            self?.onResume?()
        }
        quitButton.onClick = { [weak self] in
            self?.onQuit?()
        }

        buttonStack.orientation = .horizontal
        buttonStack.spacing = 8
        buttonStack.alignment = .centerY
        buttonStack.addArrangedSubview(resumeButton)
        buttonStack.addArrangedSubview(quitButton)

        rootStack.orientation = .horizontal
        rootStack.spacing = 12
        rootStack.alignment = .centerY
        rootStack.translatesAutoresizingMaskIntoConstraints = false
        rootStack.addArrangedSubview(iconView)
        rootStack.addArrangedSubview(textStack)
        rootStack.addArrangedSubview(buttonStack)
        rootStack.setCustomSpacing(16, after: textStack)
        addSubview(rootStack)

        let iconW = iconView.widthAnchor.constraint(equalToConstant: 40)
        let iconH = iconView.heightAnchor.constraint(equalToConstant: 40)
        let dotW = dotView.widthAnchor.constraint(equalToConstant: 9)
        let dotH = dotView.heightAnchor.constraint(equalToConstant: 9)
        let rootLeading = rootStack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10)
        let rootTrailing = rootStack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -14)
        let rootTop = rootStack.topAnchor.constraint(equalTo: topAnchor, constant: 6)
        let rootBottom = rootStack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -6)
        let height = heightAnchor.constraint(equalToConstant: 52)
        let titleMaxW = titleLabel.widthAnchor.constraint(lessThanOrEqualToConstant: 280)

        iconWidthConstraint = iconW
        iconHeightConstraint = iconH
        dotWidthConstraint = dotW
        dotHeightConstraint = dotH
        rootLeadingConstraint = rootLeading
        rootTrailingConstraint = rootTrailing
        rootTopConstraint = rootTop
        rootBottomConstraint = rootBottom
        heightConstraint = height
        titleMaxWidthConstraint = titleMaxW

        NSLayoutConstraint.activate([
            iconW,
            iconH,
            dotW,
            dotH,
            rootLeading,
            rootTrailing,
            rootTop,
            rootBottom,
            height,
            titleMaxW,
        ])
    }

    func updateLayout(for viewportSize: CGSize) {
        guard viewportSize.width > 0, viewportSize.height > 0 else { return }
        let scale = UIScale.factor(for: viewportSize)
        titleMaxWidthConstraint?.constant = floor(min(viewportSize.width * 0.24, 280 * scale))
        guard abs(scale - currentScale) > 0.01 else { return }
        currentScale = scale

        layer?.cornerRadius = 26 * scale
        let iconSize = round(40 * scale)
        iconWidthConstraint?.constant = iconSize
        iconHeightConstraint?.constant = iconSize
        iconView.layer?.cornerRadius = round(10 * scale)

        let dotSize = round(9 * scale)
        dotWidthConstraint?.constant = dotSize
        dotHeightConstraint?.constant = dotSize
        dotView.layer?.cornerRadius = dotSize / 2

        statusLabel.font = .systemFont(ofSize: round(12 * scale), weight: .bold)
        titleLabel.font = .systemFont(ofSize: round(17 * scale), weight: .semibold)
        statusRow.spacing = round(6 * scale)
        buttonStack.spacing = round(8 * scale)
        rootStack.spacing = round(12 * scale)
        rootStack.setCustomSpacing(round(16 * scale), after: textStack)

        rootLeadingConstraint?.constant = round(10 * scale)
        rootTrailingConstraint?.constant = -round(14 * scale)
        rootTopConstraint?.constant = round(6 * scale)
        rootBottomConstraint?.constant = -round(6 * scale)
        heightConstraint?.constant = round(52 * scale)
        layer?.cornerRadius = round(26 * scale)

        resumeButton.updateScale(scale)
        quitButton.updateScale(scale)
    }

    func updateHints(glyphs: ControllerGlyphs, isControllerConnected: Bool) {
        if isControllerConnected {
            quitButton.configure(title: "Quit", symbol: glyphs.x)
        } else {
            quitButton.configure(title: "Quit (Q)", symbol: "xmark")
        }
    }

    func setFocusedTarget(_ target: FocusTarget) {
        focusedTarget = target
        resumeButton.setHighlighted(target == .resume)
        quitButton.setHighlighted(target == .quit)
        layer?.borderColor = target == .none
            ? Theme.subtleBorder.cgColor
            : NSColor(white: 1.0, alpha: 0.30).cgColor
    }

    @discardableResult
    func confirmFocused() -> Bool {
        switch focusedTarget {
        case .resume:
            onResume?()
            return true
        case .quit:
            onQuit?()
            return true
        case .none:
            return false
        }
    }

    override func layout() {
        super.layout()
        layer?.updateRoundedShadowPath()
    }

    func setActiveGame(_ game: GameEntry?, icon: NSImage? = nil, isPaused: Bool = false) {
        iconLoadTask?.cancel()
        iconLoadTask = nil

        guard let game else {
            hasActiveGame = false
            dotView.layer?.setPulseAnimation(false)
            setFocusedTarget(.none)
            guard !isHidden else {
                titleLabel.stringValue = ""
                iconView.image = nil
                return
            }
            let token = UUID()
            transitionToken = token
            let timing = CAMediaTimingFunction(name: .easeIn)
            let targetTransform = CATransform3DMakeTranslation(0, 10 * currentScale, 0)
            layer?.removeAnimation(forKey: "transform")
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            layer?.transform = targetTransform
            CATransaction.commit()
            layer?.animateKeyPath(
                "transform",
                from: NSValue(caTransform3D: CATransform3DIdentity),
                to: NSValue(caTransform3D: targetTransform),
                duration: 0.22,
                timing: timing
            )
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.22
                ctx.timingFunction = timing
                animator().alphaValue = 0
            } completionHandler: { [weak self] in
                Task { @MainActor in
                    guard let self, self.transitionToken == token else { return }
                    self.alphaValue = 0
                    self.isHidden = true
                    self.titleLabel.stringValue = ""
                    self.iconView.image = nil
                    CATransaction.begin()
                    CATransaction.setDisableActions(true)
                    self.layer?.transform = CATransform3DIdentity
                    CATransaction.commit()
                }
            }
            return
        }

        hasActiveGame = true
        transitionToken = UUID()
        layer?.removeAnimation(forKey: "transform")
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer?.transform = CATransform3DIdentity
        CATransaction.commit()

        statusLabel.stringValue = isPaused ? "PAUSED" : "RUNNING"
        dotView.layer?.backgroundColor = (isPaused ? Theme.lowBattery : Theme.chargingBattery).cgColor
        dotView.layer?.setPulseAnimation(!isPaused)
        titleLabel.stringValue = game.title

        if let icon {
            iconView.contentTintColor = nil
            iconView.image = icon
        } else {
            iconView.image = NSImage(systemSymbolName: "gamecontroller.fill", accessibilityDescription: nil)
            iconView.contentTintColor = Theme.mutedText
            let appURL = game.appURL
            let iconURL = game.iconURL
            iconLoadTask = Task { [weak self] in
                let loaded = await GameAssetStore.shared.assets(for: appURL, iconURL: iconURL)?.image
                guard let self, !Task.isCancelled, let loaded else { return }
                iconView.contentTintColor = nil
                iconView.image = loaded
            }
        }

        if isTemporarilySuppressed {
            alphaValue = 0
            isHidden = true
            return
        }

        if isHidden || alphaValue < 0.05 {
            alphaValue = 0
            isHidden = false
            layoutSubtreeIfNeeded()
            let timing = CAMediaTimingFunction(controlPoints: 0.22, 1.0, 0.36, 1.0)
            layer?.animateKeyPath(
                "transform",
                from: NSValue(caTransform3D: CATransform3DMakeTranslation(0, 8 * currentScale, 0)),
                to: NSValue(caTransform3D: CATransform3DIdentity),
                duration: 0.20,
                timing: timing
            )
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.20
                ctx.timingFunction = timing
                animator().alphaValue = 1
            }
        } else {
            alphaValue = 1
        }
    }
}
