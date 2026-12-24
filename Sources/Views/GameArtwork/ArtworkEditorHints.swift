import AppKit

/// Builds the Artwork Editor's controller / keyboard hint bar, rebuilding only when its content changes.
@MainActor
struct ArtworkEditorHints {
    struct State: Equatable {
        let isBrowsing: Bool
        let confirmLabel: String
        let showReset: Bool
        let isControllerConnected: Bool
        let glyphs: ControllerGlyphs
        let scale: CGFloat
    }

    struct Actions {
        let switchTab: () -> Void
        let confirm: () -> Void
        let reset: () -> Void
        let back: () -> Void
    }

    private var lastState: State?

    mutating func invalidate() {
        lastState = nil
    }

    mutating func populate(_ stack: NSStackView, state: State, actions: Actions) {
        guard state != lastState else { return }
        lastState = state
        let glyphs = state.glyphs
        var hints: [(symbol: String, controllerText: String, keyboardText: String, action: (() -> Void)?)] = [
            HintStackBuilder.item(symbol: glyphs.lb, label: "Switch Tab", key: "Q / E", action: actions.switchTab),
        ]
        if state.isBrowsing {
            hints.append(HintStackBuilder.item(symbol: "dpad", label: "Navigate", key: "Arrows"))
        }
        hints.append(HintStackBuilder.item(symbol: glyphs.a, label: state.confirmLabel, key: "Return", action: actions.confirm))
        if state.showReset {
            hints.append(HintStackBuilder.item(symbol: glyphs.l3, label: "Reset", key: "R", action: actions.reset))
        }
        hints.append(HintStackBuilder.item(symbol: glyphs.b, label: "Back", key: "Esc", action: actions.back))
        let scale = max(state.scale, UIScale.minFactor)
        HintStackBuilder.populateHintStack(
            stack,
            hints: hints,
            isControllerConnected: state.isControllerConnected,
            fontSize: round(18 * scale),
            glyphSize: round(22 * scale)
        )
    }
}
